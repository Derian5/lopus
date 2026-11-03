param([Parameter(Mandatory=$true)][string]$OutputPath)
Add-Type -AssemblyName System.Drawing
$root = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot "../.."))
$manifest = [System.IO.File]::ReadAllText((Join-Path $root "graphics/generated/runware/source/job_items/manifest.json")) | ConvertFrom-Json
$bitmap = New-Object System.Drawing.Bitmap(768, 640)
$graphics = [System.Drawing.Graphics]::FromImage($bitmap)
$graphics.Clear([System.Drawing.Color]::FromArgb(22, 22, 22))
$font = New-Object System.Drawing.Font("Arial", 8)
try {
    $index = 0
    foreach ($entry in $manifest.images) {
        $x = ($index % 6) * 128
        $y = [math]::Floor($index / 6) * 160
        $image = [System.Drawing.Image]::FromFile((Join-Path $root $entry.source_path))
        try { $graphics.DrawImage($image, $x, $y, 128, 128) } finally { $image.Dispose() }
        $label = $entry.slug.Replace('_', ' ')
        $rect = New-Object System.Drawing.RectangleF($x, ($y + 128), 128, 32)
        $graphics.DrawString($label, $font, [System.Drawing.Brushes]::White, $rect)
        $index++
    }
    $bitmap.Save($OutputPath, [System.Drawing.Imaging.ImageFormat]::Png)
} finally {
    $font.Dispose()
    $graphics.Dispose()
    $bitmap.Dispose()
}
