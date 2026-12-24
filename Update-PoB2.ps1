# Windows updater for an existing private fork installation. Close PoB2 first.
[CmdletBinding()]
param(
    [ValidateSet('test/worker-tree-tools','personal','personal-perfimproved','optimize-tree','show-best','node-power-per-point')]
    [string]$Branch = 'test/worker-tree-tools',
    [string]$InstallPath = (Join-Path $env:APPDATA 'Path of Building Community (PoE2) - My Fork')
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$root = (Get-Item -LiteralPath $InstallPath).FullName
$sourceLayout = Test-Path -LiteralPath (Join-Path $root 'src\Launch.lua') -PathType Leaf
$program = if ($sourceLayout) { Join-Path $root 'src' } else { $root }
$manifestPath = Join-Path $root 'manifest.xml'
if (!(Test-Path -LiteralPath (Join-Path $program 'Launch.lua') -PathType Leaf) -or
    !(Test-Path -LiteralPath $manifestPath -PathType Leaf) -or (Test-Path -LiteralPath (Join-Path $root '.git'))) {
    throw "Expected an extracted PoB2 installation in $root."
}
if (Get-Process -Name '*Building*' -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path.StartsWith($root + '\', [StringComparison]::OrdinalIgnoreCase) }) {
    throw 'Close your copy of Path of Building before updating.'
}
[xml]$old = [IO.File]::ReadAllText($manifestPath)
$version = if ($Branch -in @('personal','personal-perfimproved','test/worker-tree-tools')) { '0.28.1' } else { '0.27.0' }
if ($old.PoBVersion.Version.number -notin @('0.25.0','0.26.0','0.27.0','0.28.0','0.28.1')) {
    throw 'This updater supports PoB2 0.25.0 through 0.28.1 only.'
}
if ([version]$old.PoBVersion.Version.number -gt [version]$version) {
    throw "The $Branch edition is still on $version. Refusing to downgrade your installation."
}
$oldFiles = @{}
foreach ($item in $old.PoBVersion.File) { $oldFiles[$item.name] = $item.sha1 }
$cachePath = $null
switch ($Branch) {
    'test/worker-tree-tools' {
        $revision = 'cf94477ef1746253c00b197bc030afd15ae56baa'
        $digest = 'afbfcda3d8f9ee32b877d8fcb6e476462b46fe4915f3d6d0388f37a8fea5642f'
        # The earlier standalone download has the same program files, but an
        # upstream manifest. Only reuse files that match the new fork manifest.
        $previous = '7659876d300634be2ae5f1a4f4fa66a0a67c3bca'
        $cache = Join-Path $env:LOCALAPPDATA 'PoB2-Tree-Workers-7659876d3'
        $marker = Join-Path $cache 'installed.txt'
        if ([IO.File]::Exists($marker) -and [IO.File]::ReadAllText($marker).Trim() -eq $previous) {
            $cachePath = Join-Path $cache "PathOfBuilding-PoE2-$previous"
        }
    }
    'personal-perfimproved' {
        $revision = '8809b035c4cfd0c7d8d3274d4e9808166817c134'
        $digest = '60d4069b4eab209dcff6ffaea5ff25ffe5f92bc72f72a869a5c3f32c14914139'
    }
    'personal' {
        $revision = '2a180ff691acb30c92793ba3ed6d2e2914f4beef'
        $digest = 'bd7138c0cc57019d913a74b9c97e0d4d8db7212bb8c220b56c98311ab67d9c8c'
    }
    'optimize-tree' {
        $revision = 'bedb26c837d7890fde6058455c29cf155a777f2d'
        $digest = '074755e92ceb0516c0ff1fd9e4fce2b6d11c745bf15dab274e4b43598f64dd39'
    }
    'show-best' {
        $revision = 'a3e24e33204bde182738272de6f93bea1047d979'
        $digest = '2d9c38e2e1968ae3d215416574f75f2a695252ab0d19bed96992db282e795ad8'
    }
    'node-power-per-point' {
        $revision = 'f895e854c305e22aea2b1ee260ab67aa61331d18'
        $digest = '4f2ec22ba787d3ca07db1f9baf60bc2537f3d5f17e7020c155c6a96b574786fd'
    }
}

# The prototype replaces these files without changing the installed manifest.
# Recognise only the published previews and only at their original paths.
$previewHashes = @{
    'Classes/CalcsTab.lua' = @('c8eb1b6c9ba85a977c7bb981000c0246fdb093f1','a9a35e16a163a20f08175d5fac52f4cf366a11a0')
    'Classes/ImportTab.lua' = '29311bb38552a843f3ed5a734502a6400c490f65'
    'Classes/TreeTab.lua' = '3c44712cb97d666b7ee8b54ec45c14476344a7b6'
    'Data/ModCache.lua' = @('fae9cbda8b74d935531ab2d5972956440f64509c','b62d04e2000aaf9edf3f69c3dd39083c2972615b')
    'Modules/ConfigOptions.lua' = @('7e6de173db038cd40c2125d709c135bdc95fcce3','6e8ce5374b53adfa236c89729a424eba208a7307')
    'Modules/ModParser.lua' = @('10eb7d9659a42266a41bbe9b9b004cf3e68b9c5d','22eaa070e3c465e8269ee3c8d320a5b5a1156b36')
}

# Earlier script-only patches predate the current installed manifest.
$patchHashes = @(
    '0b5e6b47a47dc9a77bb0fde6696efb2bf5a09b75'
    '12595a77a2550886fc25748d1c2809f736e5a54a'
    '1400ac8b416f031833c4ef3e2958f52df6ef4821'
    '25c5159a767be014a49f4c7d16937fe1e178b665'
    '29dc550485774114274d175cf86bb55a34bc8fdb'
    '2ab584423e260e07ad27109af78916b1cd7ef633'
    '345ccc776d78fc1b9388aaf02a4ff6355e017d89'
    '394062c89c7d16d88a14dd028c92b2c037a9cc74'
    '485750a5b6b66a3b6d05924e4489a68f4faeb4be'
    '54fa46e8c809099f074da99d9ceb448f7fdeaed9'
    '589e40eadca36fc9f08fa317307f5807ccfcff56'
    '5c9e8a681ea3dba7febdbef61ae6a4f3d234d5f9'
    '60dad1f58564027ea648f77415116fa327f6ef47'
    '66f81ae78e974cf9dbdbae2c72aa236bfc1388f2'
    '73830fbea1384319f7b83d617ce9daacfdca5231'
    '76b39aba48766f318ed3713f0f3d2b4d36e0b175'
    '79e449ebbe66788e3167655b90c7fc688f18b556'
    '83554041dfb66ed30d1980a80336184a2790014e'
    '8468162153c002034455fa7700d52f154fa5e034'
    '8d57b370b102f850bd92386cda7fa3ae527063a9'
    '8f8207996a2225502ce6187fb770385773c6b2d1'
    '93692728c5ee11730499cf9e97452e9fa2209712'
    '9735593295598a8972e02695d3b11683e0d05b09'
    '9978e6497d56547cb1786eae241599ff4da17d64'
    '9e7cff2296969f069bb759a6353eca41b3201f53'
    'a0523a9a7bf7f67f5af76f9344f59a610f7e240d'
    'a34537f5cbb8e6584b4d18373f8ff23546fe21c3'
    'a5018f6891f13adfde75399ae824579290632165'
    'a7804976587cff3c2cbca71827a11e53caa6581c'
    'a85a5832b502199e92d0e7eb84ba5c69d103dd67'
    'a9fb67028d5a43dcb8e64650c488cff3b310ae50'
    'abf1fabcfc4e43a8a4a59c224a77c38159ba117b'
    'b57baae34d65566dc8cf5e488fffde6edda763d9'
    'b5db3a3946a0c0543505662bd9f252ac350f4484'
    'b922d4a2698dbd7ae01a966039c2b41f7bc86ae6'
    'b960d53ad395a71c9a62b421d6994067e23d55fc'
    'bafc21e6ca4027fb9ceae96323e5fd6b83558a48'
    'c0f614986b36a9e35baa621c3ad9e3728952d7c4'
    'c9b72320c284bbf99322e252782235f229b90267'
    'd4960e7a64271eafc4b687063cf903d02bfa6037'
    'd556ddf8bcf28c23bbd6ee647f1306398f99895e'
    'e2a2c334a15bfa79cf1a7eeaea72c9154012df9c'
    'e946c5b943ed3cf96ea7de06c2c98d9248de3ac5'
)
function Get-PoBFileDigest([string]$File) {
    $raw = [IO.File]::ReadAllBytes($File)
    if ([Array]::IndexOf($raw, [byte]0) -lt 0) {
        # The Windows manifest hashes text with CRLF line endings.
        $encoding = [Text.Encoding]::GetEncoding(28591)
        $raw = $encoding.GetBytes(($encoding.GetString($raw) -replace '\r\n?|\n', [Environment]::NewLine))
    }
    $sha = [Security.Cryptography.SHA1]::Create()
    try { [BitConverter]::ToString($sha.ComputeHash($raw)).Replace('-','') }
    finally { $sha.Dispose() }
}

function Copy-PoBReleaseFile([string]$RelativePath, [string]$Destination) {
    if ($archive) {
        $entry = $archive.GetEntry("PathOfBuilding-PoE2-$revision/$RelativePath")
        [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $Destination)
    } else {
        $uri = "https://raw.githubusercontent.com/Divinicus1st/PathOfBuilding-PoE2/$revision/$RelativePath"
        Invoke-WebRequest -UseBasicParsing -Uri $uri -OutFile $Destination -TimeoutSec 120
    }
}

# Stage on the same volume so replaced files can be rolled back on any error.
Add-Type -AssemblyName System.IO.Compression.FileSystem
$stage = Join-Path $root ('.pob-update-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($stage)
$files = [ordered]@{}
$done = [Collections.Generic.Stack[string]]::new()
$keepStage = $false
try {
    $archive = $null
    if ($old.PoBVersion.Version.number -eq $version -or $cachePath) {
        Write-Host "Checking PoB2 $version ($Branch) for changed files..."
    } else {
        $zip = Join-Path $stage 'pob.zip'
        Write-Host "Downloading PoB2 $version ($Branch)..."
        Invoke-WebRequest -UseBasicParsing -Uri "https://codeload.github.com/Divinicus1st/PathOfBuilding-PoE2/zip/$revision" -OutFile $zip -TimeoutSec 900
        $archive = [IO.Compression.ZipFile]::OpenRead($zip)
    }
    try {
        $manifest = Join-Path $stage 'manifest.xml'
        Copy-PoBReleaseFile 'manifest.xml' $manifest
        if ((Get-FileHash -LiteralPath $manifest -Algorithm SHA256).Hash -ne $digest) { throw 'Invalid release manifest.' }
        [xml]$new = [IO.File]::ReadAllText($manifest)
        if ($new.PoBVersion.Version.number -ne $version) { throw 'Unexpected release version.' }
        Write-Host 'Checking the installed files and verifying the download...'
        foreach ($item in $new.PoBVersion.File) {
            # Runtime binaries are unchanged across the supported releases.
            if ($item.part -eq 'runtime') { continue }
            $name = $item.name
            $relative = if ($item.part -eq 'default') { $name } else { "src/$name" }
            $target = if ($sourceLayout) { Join-Path $root $relative } else { Join-Path $root $name }
            if (Test-Path -LiteralPath $target -PathType Leaf) {
                if ($oldFiles[$name] -eq $item.sha1 -and !$previewHashes.ContainsKey($name) -and $name -notmatch '^(Classes/(CalcsTab|TreeTab|PassiveSpec|PassiveTreeView|DropDownControl|PowerReportListControl)|Modules/(Build|BuildDisplayStats|BestPassives|OptimizeAllocation|OptimizeTree|PassiveRoutes|CalcOffence|CalcDefence|CalcSections|Data|ConfigOptions|ModParser)|Data/ModCache)\.lua$') { continue }
                $current = Get-PoBFileDigest $target
                if ($current -eq $item.sha1) { continue }
                if ($current -ne $oldFiles[$name] -and $current -notin $patchHashes -and $current -notin $previewHashes[$name]) {
                    throw "Local edits or unexpected version in $target. No files replaced."
                }
            }
            $temp = Join-Path $stage ([string]$files.Count + '.new')
            $cached = if ($cachePath) { Join-Path $cachePath $relative }
            if ($cached -and [IO.File]::Exists($cached) -and (Get-PoBFileDigest $cached) -eq $item.sha1) {
                [IO.File]::Copy($cached, $temp)
            } else {
                Copy-PoBReleaseFile $relative $temp
            }
            if ((Get-PoBFileDigest $temp) -ne $item.sha1) { throw "Verification failed for $name." }
            $files[$target] = $temp
        }
        # Retire unmodified files only. Keep the source tree's own headless definitions.
        if ($version -eq '0.28.1') {
            $obsolete = @('Data/Bases/shield.lua','Data/Uniques/shield.lua')
            if ($Branch -ne 'personal-perfimproved') {
                $obsolete += 'Modules/PassiveCPU.lua','Modules/PassivePool.lua','Modules/PassiveWorker.lua'
            }
            if ($Branch -ne 'test/worker-tree-tools') {
                $obsolete += 'Modules/PowerReportStats.lua','Modules/PowerReportWorker.lua',
                    'Modules/PowerReportWorkerCount.lua','Modules/PowerReportWorkerRuntime.lua'
            }
            if ($Branch -eq 'personal') {
                if (!$sourceLayout) { $obsolete += '_SimpleGraphic.def.lua' }
            }
            foreach ($name in $obsolete) {
                $target = Join-Path $program $name
                if ($oldFiles[$name] -and (Test-Path -LiteralPath $target -PathType Leaf) -and
                    (Get-PoBFileDigest $target) -eq $oldFiles[$name]) {
                    $files[$target] = Join-Path $stage ([string]$files.Count + '.retired')
                }
            }
        }
        if (!$sourceLayout) {
            $new.PoBVersion.Version.SetAttribute('branch', $Branch)
            $new.PoBVersion.Version.SetAttribute('platform', 'win32')
            $new.Save($manifest)
        }
        $files[$manifestPath] = $manifest
    } finally { if ($archive) { $archive.Dispose() } }

    try {
        foreach ($target in $files.Keys) {
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
            if ($files[$target].EndsWith('.retired')) {
                [IO.File]::Move($target, $files[$target] + '.old')
            } elseif ([IO.File]::Exists($target)) {
                [IO.File]::Replace($files[$target], $target, $files[$target] + '.old')
            } else {
                [IO.File]::Move($files[$target], $target)
            }
            $done.Push($target)
        }
    } catch {
        $failure = $_
        while ($done.Count) {
            $target = $done.Pop()
            $prior = $files[$target] + '.old'
            try {
                if ($files[$target].EndsWith('.retired')) { [IO.File]::Move($prior, $target) }
                elseif ([IO.File]::Exists($prior)) { [IO.File]::Replace($prior, $target, [NullString]::Value) }
                else { [IO.File]::Move($target, $files[$target]) }
            } catch { $keepStage = $true }
        }
        if ($keepStage) { throw "Rollback incomplete. Recovery files are in $stage." }
        throw $failure
    }
    Write-Host "PoB2 $version ($Branch) is ready in $root. Reopen PoB2 as usual." -ForegroundColor Green
} finally {
    if (!$keepStage -and [IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($stage)) -eq $root -and
        [IO.Path]::GetFileName($stage) -match '^\.pob-update-[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $stage -Recurse -Force
    }
}
