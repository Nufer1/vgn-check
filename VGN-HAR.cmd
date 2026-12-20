@echo off
setlocal DisableDelayedExpansion
set "VGN_SELF=%~f0"
set "VGN_HAR=%~1"
powershell.exe -NoProfile -Command "$s=[IO.File]::ReadAllText($env:VGN_SELF); & ([scriptblock]::Create(($s -split '###PS###\r?\n',2)[1]))"
if errorlevel 1 echo Check failed.
pause
exit /b
###PS###
$ErrorActionPreference='Stop'
Write-Host 'VGN | Анализ локального HAR. Только hub.vgnlab.com. Часовой пояс компьютера.'
try {
  $path=$env:VGN_HAR
  if(!$path){
    Add-Type -AssemblyName System.Windows.Forms
    $dialog=New-Object Windows.Forms.OpenFileDialog
    $dialog.Filter='HTTP Archive (*.har)|*.har'
    if($dialog.ShowDialog() -ne 'OK'){return}
    $path=$dialog.FileName
  }
  if($path -notmatch '^[a-zA-Z]:\\.+\.har$'){throw 'path'}
  $file=Get-Item -LiteralPath $path
  if($file.Length -gt 100MB){Write-Warning 'HAR больше 100 МБ. Экспортируйте только запросы VGN.';return}
  $doc=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($file.FullName))
  if($null -eq $doc.log.entries){throw 'format'}
} catch {Write-Warning 'Не удалось прочитать HAR. Выберите локальный файл .har из вкладки Network.';exit 1}
$bad=0
$rows=foreach($e in $doc.log.entries){
  $uri=$null
  if(![uri]::TryCreate([string]$e.request.url,[UriKind]::Absolute,[ref]$uri)){continue}
  if($uri.Scheme -notin 'http','https' -or $uri.Host -ne 'hub.vgnlab.com'){continue}
  try{
    $stamp=[DateTimeOffset]::Parse([string]$e.startedDateTime,[Globalization.CultureInfo]::InvariantCulture).ToLocalTime()
  }catch{$bad++;continue}
  $kind=if($e._resourceType -eq 'document'){'документ'}elseif($uri.AbsolutePath -eq '/'){'корневой URL'}else{'ресурс'}
  [pscustomobject]@{Время=$stamp.ToString('yyyy-MM-dd HH:mm:ss zzz');Тип=$kind}
}
if($rows){
  $rows | Group-Object Время,Тип | Sort-Object Name -Descending | ForEach-Object {
    Write-Host ('{0} | {1} | {2}' -f $_.Group[0].Время,$_.Group[0].Тип,$_.Count)
  }
}else{Write-Host 'В HAR нет совпадений с распознанной датой.'}
Write-Host "Запросов с датой: $(@($rows).Count) | без даты: $bad"
Write-Host 'Показано начало запросов из файла. История до начала записи и действия с макросами неизвестны.'
