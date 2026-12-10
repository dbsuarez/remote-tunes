<#
  Makes the printed songbook (PDF) from a folder of numbered songs: songbook_by_title.pdf and songbook_by_artist.pdf.

    .\make_songbook.ps1                                                  E:\temp\songbook_src -> E:\temp\songbook_pdf
    .\make_songbook.ps1 -Title "Dan's Karaoke" -Out D:\books

  Needs Python; the PDF library (reportlab) is installed by itself the first time.
#>
param(
  [string]$Source = 'E:\temp\songbook_src',
  [string]$Out = 'E:\temp\songbook_pdf',
  [string]$Title = 'Karaoke Songbook',
  [string]$Repo = ''
)
$ErrorActionPreference = 'Stop'
if (-not $Repo) {
  $here = Split-Path -Parent $MyInvocation.MyCommand.Path
  if (Test-Path (Join-Path $here 'make_songbook_pdf.py')) { $script = Join-Path $here 'make_songbook_pdf.py' } else { $script = 'D:\Development\remote_tunes\tool\make_songbook_pdf.py' }
} else { $script = Join-Path $Repo 'tool\make_songbook_pdf.py' }
if (-not (Test-Path $script)) { throw "make_songbook_pdf.py is not at $script (use -Repo)" }
if (-not (Test-Path $Source)) { throw "The songs folder is not there: $Source" }
python -c "import reportlab" 2>$null
if ($LASTEXITCODE -ne 0) { Write-Host 'Installing the PDF library (once) ...' -ForegroundColor Cyan; python -m pip install reportlab; if ($LASTEXITCODE -ne 0) { throw 'Could not install reportlab.' } }
python $script $Source $Out --title $Title
if ($LASTEXITCODE -ne 0) { throw 'The songbook could not be made.' }
Write-Host "Done: $Out" -ForegroundColor Green
