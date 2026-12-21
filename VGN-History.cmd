@echo off
setlocal DisableDelayedExpansion
set "VGN_SCRIPT=%~f0"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -Command "$s=[IO.File]::ReadAllText($env:VGN_SCRIPT); & ([scriptblock]::Create(($s -split '###HISTORY###\r?\n',2)[1]))"
exit /b %errorlevel%
###HISTORY###
$ErrorActionPreference='Stop'
Write-Host 'VGN | hub.vgnlab.com | История текущего пользователя, только чтение'
Write-Host 'Используйте с согласия владельца. Даты указаны по местному времени.'
if(!(Test-Path "$env:SystemRoot\System32\winsqlite3.dll")){Write-Warning 'Отсутствует системная библиотека WinSQLite3.';exit 1}
$src=@'
using System;
using System.Runtime.InteropServices;
using System.Text;
using System.Collections.Generic;
public static class VgnHistory {
 const string dll=@"__DLL__";
 [DllImport(dll,CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_open_v2(byte[] path,out IntPtr db,int flags,IntPtr vfs);
 [DllImport(dll,CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_close(IntPtr db);
 [DllImport(dll,CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_prepare_v2(IntPtr db,byte[] sql,int size,out IntPtr stmt,IntPtr tail);
 [DllImport(dll,CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_step(IntPtr stmt);
 [DllImport(dll,CallingConvention=CallingConvention.Cdecl)] static extern long sqlite3_column_int64(IntPtr stmt,int col);
 [DllImport(dll,CallingConvention=CallingConvention.Cdecl)] static extern int sqlite3_finalize(IntPtr stmt);
 static void Check(int rc){
   if(rc!=0) throw new Exception("SQLite "+rc+(rc==5||rc==6?" | База занята. Закройте браузер и повторите.":rc==14||rc==3||rc==8?" | Не удалось открыть базу для чтения.":" | Ошибка чтения истории."));
 }
 public static long[] Read(string path,bool firefox,bool landing){
   IntPtr db=IntPtr.Zero, st=IntPtr.Zero;
   var times=new List<long>();
   try {
     Check(sqlite3_open_v2(Encoding.UTF8.GetBytes(path+"\0"),out db,1,IntPtr.Zero));
     string query=firefox?"SELECT v.visit_date FROM moz_places u JOIN moz_historyvisits v ON v.place_id=u.id WHERE v.visit_date>0 AND v.visit_type NOT IN (4,7,8,9)":"SELECT v.visit_time FROM urls u JOIN visits v ON v.url=u.id WHERE v.visit_time>0 AND (v.transition & 255) NOT IN (3,4)";
     if(landing) query+=" AND (u.url LIKE 'https://vgnlab.com/pages/vgn-hub%' OR u.url LIKE 'http://vgnlab.com/pages/vgn-hub%') AND substr(u.url,instr(u.url,'://')+3,24)='vgnlab.com/pages/vgn-hub' AND substr(u.url,instr(u.url,'://')+27,1) IN ('','/','?','#') ORDER BY 1 DESC LIMIT 50";
     else query+=" AND (u.url LIKE 'https://hub.vgnlab.com%' OR u.url LIKE 'http://hub.vgnlab.com%') AND lower(substr(u.url,instr(u.url,'://')+3,14))='hub.vgnlab.com' AND substr(u.url,instr(u.url,'://')+17,1) IN ('','/','?','#') ORDER BY 1 DESC LIMIT 50";
     byte[] sql=Encoding.UTF8.GetBytes(query+"\0");
     Check(sqlite3_prepare_v2(db,sql,-1,out st,IntPtr.Zero));
     int rc;
     while((rc=sqlite3_step(st))==100)times.Add(sqlite3_column_int64(st,0));
     if(rc!=101)Check(rc);
     return times.ToArray();
   } finally {if(st!=IntPtr.Zero)sqlite3_finalize(st);if(db!=IntPtr.Zero)sqlite3_close(db);}
 }
}
'@
Add-Type -TypeDefinition $src.Replace('__DLL__',"$env:SystemRoot\System32\winsqlite3.dll")
$stats=@{ok=0;failed=0;denied=0}
$report=[ordered]@{}
function Set-Result($label,$status,$hubCount='-',$pageCount='-'){
  $report[$label]=[pscustomobject]@{'Профиль'=$label;'Результат'=$status;'Драйвер'=$hubCount;'Страница'=$pageCount}
}
$pending=New-Object 'System.Collections.Generic.List[object]'
$all=New-Object 'System.Collections.Generic.List[object]'
function Read-VgnProfile($path,$name,$fox,$retry=$false){
  try{
    $file=Get-Item -LiteralPath $path -Force
    if($file.Attributes -band [IO.FileAttributes]::ReparsePoint){return}
    if(!$retry){
      Write-Host "Проверка $name"
      $test=[IO.File]::Open($file.FullName,'Open','Read','ReadWrite, Delete')
      $test.Dispose()
    }
    $hub=[VgnHistory]::Read($file.FullName,$fox,$false)
    $page=[VgnHistory]::Read($file.FullName,$fox,$true)
    Set-Result $name "Прочитано" $hub.Length $page.Length
    foreach($landing in $false,$true){
      if($landing){$times=$page;$site='vgnlab.com/pages/vgn-hub'}else{$times=$hub;$site='hub.vgnlab.com'}
      foreach($t in $times){
        $epoch=if($fox){116444736000000000L}else{0L}
        $date=[DateTimeOffset]::FromFileTime($epoch+$t*10)
        $all.Add([pscustomobject]@{Date=$date;Profile=$name;Site=$site})
      }
    }
    $stats.ok++
  }catch [System.Management.Automation.ItemNotFoundException] {return}
  catch{
    $e=$_.Exception.GetBaseException()
    $code=$e.HResult -band 65535
    if($e -is [UnauthorizedAccessException]){
      $stats.denied++
      $stats.failed++
      Set-Result $name "Нет доступа (Win $code)"
    }elseif($e.Message -match '^SQLite (5|6) ' -or ($e -is [IO.IOException] -and $code -in 32,33)){
      if(!$retry){Write-Warning "$name | База занята."}
      $pending.Add([pscustomobject]@{path=$path;name=$name;fox=$fox})
    }else{$stats.failed++;Set-Result $name "Ошибка чтения";Write-Warning "$name | $($e.Message)"}
  }
}
function Read-VgnRoot($base,$rel,$fox){
  try{
    $root=Join-Path $base $rel
    $profiles=Get-ChildItem -LiteralPath $root -Directory -Force
    if(!$fox){Read-VgnProfile "$root\History" $rel $false}
    foreach($d in $profiles){
      if($d.Attributes -band [IO.FileAttributes]::ReparsePoint){continue}
      $leaf=if($fox){'places.sqlite'}else{'History'}
      if([IO.File]::Exists("$($d.FullName)\$leaf") -or $fox -or $d.Name -match '^(Default|Profile \d+)$'){
        Read-VgnProfile "$($d.FullName)\$leaf" "$rel\$($d.Name)" $fox
      }
    }
  }catch [System.Management.Automation.ItemNotFoundException] {return}
  catch{$stats.failed++;Write-Warning "$rel | $($_.Exception.Message)"}
}
foreach($app in 'Thorium','Google\Chrome','Google\Chrome Beta','Google\Chrome SxS','Google\Chrome Dev','Microsoft\Edge','Microsoft\Edge Beta','Microsoft\Edge Dev','BraveSoftware\Brave-Browser','Yandex\YandexBrowser','Vivaldi','Chromium','CentBrowser','AVAST Software\Browser','AVG\Browser'){
  Read-VgnRoot $env:LOCALAPPDATA "$app\User Data" $false
}
foreach($app in 'Opera Stable','Opera GX Stable','Opera Developer','Opera Next'){Read-VgnRoot $env:APPDATA "Opera Software\$app" $false}
foreach($app in 'Mozilla\Firefox','Waterfox','LibreWolf','Floorp','zen'){Read-VgnRoot $env:APPDATA "$app\Profiles" $true}
if($pending.Count){
  Write-Host 'Сохраните работу и выйдите из указанных браузеров через меню. Повторяю проверку до 30 секунд.'
  for($i=0;$i -lt 10 -and $pending.Count;$i++){
    Start-Sleep -Seconds 3
    $batch=$pending.ToArray()
    $pending.Clear()
    foreach($item in $batch){Read-VgnProfile $item.path $item.name $item.fox $true}
  }
  foreach($item in $pending){Set-Result $item.name "Занято";Write-Warning "$($item.name) | База по-прежнему занята."; $stats.failed++}
}
if($report.Count){
  Write-Host 'Результаты по профилям (до 50 записей каждого типа)'
  $report.Values | Format-Table -AutoSize | Out-String -Width 160 | Write-Host
}
Write-Host "Прочитано баз: $($stats.ok) | Отказов в доступе: $($stats.denied) | Других ошибок: $($stats.failed-$stats.denied)"
if($stats.failed){
  Write-Warning 'Проверка неполная. Прочерк означает, что данные неизвестны.'
  Write-Host 'С согласия владельца откройте нужный профиль, нажмите Ctrl+H и найдите hub.vgnlab.com.'
  Write-Host 'Сверьте адрес записи. Для проверки страницы со ссылкой отдельно найдите vgnlab.com/pages/vgn-hub.'
}
if($all.Count){
  Write-Host 'Последние записи истории (до 50), сначала новые'
  foreach($site in 'hub.vgnlab.com','vgnlab.com/pages/vgn-hub'){
    $items=@($all | Where-Object Site -eq $site | Sort-Object Date -Descending | Select-Object -First 50)
    Write-Host "$site | показано: $($items.Count)"
    foreach($entry in $items){Write-Host ($entry.Date.ToString('yyyy-MM-dd HH:mm:ss zzz')+' | '+$entry.Profile)}
  }
  Write-Host 'Страница VGN со ссылкой на драйвер сама по себе не подтверждает открытие драйвера.'
}elseif(!$stats.ok){Write-Warning 'Историю прочитать не удалось.';exit 2}
else{Write-Host 'В прочитанных базах записей VGN нет.'}
Write-Host 'История может быть синхронизирована. Запись не доказывает использование макроса.'
Write-Host 'Удалённые записи и приватные окна не восстанавливаются.'
if($stats.failed){exit 2}
exit 0
