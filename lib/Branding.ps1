# EZBG branding: name, version, banner, colour and voice in one place.
# ASCII only.

$script:Ezbg = [pscustomobject]@{
    Name        = 'EZBG'
    Long        = 'EZBG Runtime Console'
    Tagline     = 'Your card, your commit, your frame budget.'
    Version     = '0.2.0'
    Codename    = 'Silver Fox'
    Machine     = 'Ryzen 7 5800X / 32 GB / RTX 3080 10 GB'
    License     = 'GPL-3.0-or-later (tool); runtimes keep their own licences'
    Author      = 'B3hnamR'
    Edition     = "B3hnam's Edition"
}

$script:EzbgBanner = @'
  ______ ______ _____   _____
 |  ____|___  /  __ \ / ____|
 | |__     / /| |__) | |  __
 |  __|   / / |  ___/| | |_ |
 | |____ / /__| |    | |__| |
 |______/_____|_|     \_____|

'@

function Write-Brand {
    $c = 'DarkYellow'
    Write-Host ''
    Write-Host $script:EzbgBanner -ForegroundColor $c
    Write-Host ("  {0} v{1}  '{2}'" -f $script:Ezbg.Long, $script:Ezbg.Version, $script:Ezbg.Codename) -ForegroundColor $c
    Write-Host ("  {0}" -f $script:Ezbg.Tagline) -ForegroundColor DarkGray
    Write-Host ''
}

function Get-EzbgStamp {
    return ('{0} v{1} ({2})' -f $script:Ezbg.Name, $script:Ezbg.Version, (Get-Date -Format 'yyyyMMdd-HHmmss'))
}
