; XAMPP for Windows（8.6.0、8.5.13、8.2.12）の部品を更新したものを入れるインストーラー（非公式）。
; インストール先に同じ系列の XAMPP（8.6.0 版は PHP 8.6 系、8.5.13 版は PHP 8.5 系、8.2.12 版は PHP 8.2 系）があるときは、新しく入れずに、
; 同梱の更新スクリプト（update-xampp.ps1）でその XAMPP を更新する（htdocs、設定、データベースのデータは残す）。
; build-installer.ps1 が ISCC.exe に次の値を渡してコンパイルする。
;   StageDir           部品ごとに分けたファイル（core、mariadb、phpmyadmin の各フォルダ）
;   UpdateKitDir       既存の XAMPP の更新に使うもの（scripts: 更新スクリプト、files: 公式の配布物）
;   NoticeFile         最初に表示する説明（installer\notice-ja.txt に版を埋めたもの）
;   AppGuid            AppId の GUID（XAMPP の版ごとに別の製品として登録する）
;   XamppVersion       もとにした XAMPP の版（例: 8.5.13）
;   PhpSeries          更新できる XAMPP の PHP の系列（例: 8.5）
;   SeriesGuide        別の系列の XAMPP を指定されたときの案内（例: PHP 8.6 系の XAMPP は XAMPP 8.6.0 版、PHP 8.5 系の …）
;   AppVersion         表示用のバージョン（例: 8.5.13-php8.5.13-apache2.4.72-mariadb10.11.20）
;   PhpVersion, ApacheVersion, MariaDbVersion, PhpMyAdminVersion
;   FileVersion        セットアップ自体のファイルバージョン（数字 4 つ）
;   OutputDir, OutputBaseFilename

#ifndef StageDir
  #error build-installer.ps1 から実行してください
#endif

[Setup]
AppId={{{#AppGuid}}
AppName=XAMPP {#XamppVersion} セキュリティ更新版（非公式）
AppVersion={#AppVersion}
AppVerName=XAMPP {#XamppVersion} セキュリティ更新版（PHP {#PhpVersion} / Apache {#ApacheVersion} / MariaDB {#MariaDbVersion}、非公式）
AppPublisher=xampp-security-update
AppPublisherURL=https://github.com/bee7813993/xampp-security-update
AppSupportURL=https://github.com/bee7813993/xampp-security-update/issues
VersionInfoVersion={#FileVersion}
DefaultDirName=C:\xampp
; 以前このインストーラーで入れたフォルダを更新するときも、インストール先と「更新しますか？」の確認を必ず見せる
; （既定の auto では、同じ AppId の製品が入っているとインストール先のページを飛ばす）
DisableDirPage=no
DisableProgramGroupPage=yes
DirExistsWarning=no
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog commandline
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
InfoBeforeFile={#NoticeFile}
OutputDir={#OutputDir}
OutputBaseFilename={#OutputBaseFilename}
Compression=lzma2/ultra64
SolidCompression=yes
LZMAUseSeparateProcess=yes
WizardStyle=modern
; 公式の XAMPP など、ほかの方法で入れた XAMPP を更新したときは、アンインストーラーを登録しない
Uninstallable=IsUninstallable
UninstallDisplayIcon={app}\xampp-control.exe
UninstallDisplayName=XAMPP {#XamppVersion} セキュリティ更新版（非公式）
SetupLogging=yes
ShowLanguageDialog=no

[Languages]
Name: "ja"; MessagesFile: "compiler:Languages\Japanese.isl"

[Types]
Name: "full"; Description: "すべて（MariaDB と phpMyAdmin を含む）"
Name: "web"; Description: "Apache と PHP だけ"
Name: "custom"; Description: "選んで入れる"; Flags: iscustom

[Components]
Name: "core"; Description: "Apache {#ApacheVersion}、PHP {#PhpVersion}、XAMPP コントロールパネル"; Types: full web custom; Flags: fixed
Name: "mariadb"; Description: "MariaDB {#MariaDbVersion}（MySQL 互換のデータベース）"; Types: full
Name: "phpmyadmin"; Description: "phpMyAdmin {#PhpMyAdminVersion}（データベースの管理画面）"; Types: full

[Tasks]
Name: "startmenuicon"; Description: "スタートメニューに XAMPP コントロールパネルを登録する"
Name: "desktopicon"; Description: "デスクトップに XAMPP コントロールパネルのアイコンを作る"; Flags: unchecked

[Files]
; 新しく入れるとき
Source: "{#StageDir}\core\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs; Components: core; Check: not IsUpdateMode
Source: "{#StageDir}\mariadb\*"; DestDir: "{app}"; Excludes: "\mysql\data"; Flags: ignoreversion recursesubdirs createallsubdirs; Components: mariadb; Check: not IsUpdateMode
; データベースの中身は、アンインストールしても消さない
Source: "{#StageDir}\mariadb\mysql\data\*"; DestDir: "{app}\mysql\data"; Flags: recursesubdirs createallsubdirs onlyifdoesntexist uninsneveruninstall; Components: mariadb; Check: not IsUpdateMode
Source: "{#StageDir}\phpmyadmin\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs; Components: phpmyadmin; Check: not IsUpdateMode
; 既存の XAMPP を更新するとき。更新スクリプトは、あとで元に戻せるよう XAMPP のフォルダに残し、
; 公式の配布物（圧縮済みの zip など）は一時フォルダに置いて、終わったら消す
Source: "{#UpdateKitDir}\scripts\*"; DestDir: "{app}\xampp-security-update"; Flags: ignoreversion; Check: IsUpdateMode
Source: "{#UpdateKitDir}\files\*"; DestDir: "{tmp}\xampp-update-files"; Flags: ignoreversion nocompression deleteafterinstall; Check: IsUpdateMode

[Icons]
Name: "{autoprograms}\XAMPP\XAMPP コントロールパネル"; Filename: "{app}\xampp-control.exe"; WorkingDir: "{app}"; Tasks: startmenuicon; Check: not IsUpdateMode
Name: "{autodesktop}\XAMPP コントロールパネル"; Filename: "{app}\xampp-control.exe"; WorkingDir: "{app}"; Tasks: desktopicon; Check: not IsUpdateMode

[Run]
Filename: "{app}\xampp-control.exe"; Description: "XAMPP コントロールパネルを起動する"; WorkingDir: "{app}"; Flags: postinstall nowait skipifsilent unchecked

[UninstallDelete]
; インストール後に作るファイル
Type: files; Name: "{app}\install\install.sys"
Type: files; Name: "{app}\apache\conf\ssl.crt\server.crt"
Type: files; Name: "{app}\apache\conf\ssl.key\server.key"

[Code]
const
  VcRedistUrl = 'https://aka.ms/vc14/vc_redist.x64.exe';
  // 更新に失敗したときのセットアップの終了コード（Inno Setup が使う 1〜8 と重ならないもの）
  UpdateFailedExitCode = 10;

var
  // インストール先に同じ系列の XAMPP があり、新しく入れずにそれを更新するとき True
  UpdateMode: Boolean;
  // 更新する XAMPP の部品の版（確認の表示用）
  UpdateTargetInfo: String;
  // 更新スクリプトの終了コードとログ
  UpdateExitCode: Integer;
  UpdateLogFile: String;

{ ファイルのバージョンが Major.Minor.Build 以上か（読んだファイルと版はログに書く） }
function VersionAtLeast(const FileName: String; Major, Minor, Build: Cardinal): Boolean;
var
  MS, LS, MinMS, MinLS: Cardinal;
  Found: Boolean;
begin
  MinMS := (Major shl 16) or Minor;
  MinLS := Build shl 16;
  Found := GetVersionNumbers(FileName, MS, LS);
  Result := Found and ((MS > MinMS) or ((MS = MinMS) and (LS >= MinLS)));
  if Found then
    Log(Format('VC++ runtime check: %s %d.%d.%d', [FileName, MS shr 16, MS and $FFFF, LS shr 16]))
  else
    Log('VC++ runtime check: ' + FileName + ' not found');
end;

// Apache Lounge の VS18 ビルドには Visual C++ ランタイム（x64）14.51.36247 以上が必要。
// セットアップは 32 ビットのプログラムなので、[Code] の sys 定数は 32 ビット用の SysWOW64 を指してしまう
// （x64 のランタイムを入れても、32 ビットのものが古いと通らない）。64 ビットの System32 を指す sysnative 定数を使う。
function InitializeSetup(): Boolean;
var
  ErrorCode: Integer;
begin
  Result := VersionAtLeast(ExpandConstant('{sysnative}\vcruntime140.dll'), 14, 51, 36247) and
    VersionAtLeast(ExpandConstant('{sysnative}\msvcp140.dll'), 14, 51, 36247);
  if not Result then
  begin
    if SuppressibleMsgBox('Apache {#ApacheVersion} の実行には、Microsoft Visual C++ 再頒布可能パッケージ（x64）14.51 以上が必要です。' + #13#10#13#10 +
      'ダウンロードを開きますか？ インストールしたあとで、このセットアップをもう一度実行してください。' + #13#10 + VcRedistUrl,
      mbConfirmation, MB_YESNO, IDNO) = IDYES then
      ShellExec('open', VcRedistUrl, '', '', SW_SHOWNORMAL, ewNoWait, ErrorCode);
  end;
end;

function IsUpdateMode: Boolean;
begin
  Result := UpdateMode;
end;

{ ファイルのバージョンの、先頭から Parts 個の数字（例: 8.5.12）。読めなければ空 }
function GetVersionText(const FileName: String; Parts: Integer): String;
var
  Version: String;
  I, Dots: Integer;
begin
  Result := '';
  if not GetVersionNumbersString(FileName, Version) then
    Exit;
  Dots := 0;
  for I := 1 to Length(Version) do
  begin
    if Version[I] = '.' then
    begin
      Dots := Dots + 1;
      if Dots = Parts then
        Break;
    end;
    Result := Result + Version[I];
  end;
end;

function IsXamppDir(const Dir: String): Boolean;
begin
  Result := FileExists(AddBackslash(Dir) + 'xampp-control.exe') or FileExists(AddBackslash(Dir) + 'apache\bin\httpd.exe');
end;

{ インストール先を調べ、新しく入れるか、そこにある XAMPP を更新するか（UpdateMode）を決める。
  使えない場合は、その理由を返す }
function CheckInstallDir(const Dir: String): String;
var
  I: Integer;
  Php: String;
begin
  Result := '';
  UpdateMode := False;
  UpdateTargetInfo := '';
  for I := 1 to Length(Dir) do
    if (Ord(Dir[I]) <= 32) or (Ord(Dir[I]) > 126) then
    begin
      Result := 'XAMPP は、空白や日本語を含むフォルダでは動きません。C:\xampp のようなフォルダを指定してください。';
      Exit;
    end;
  if not IsXamppDir(Dir) then
    Exit;
  Php := GetVersionText(AddBackslash(Dir) + 'php\php8ts.dll', 3);
  if Php = '' then
  begin
    Result := 'このフォルダには XAMPP がありますが、PHP（php\php8ts.dll）が見つからないため、更新できません。別のフォルダを指定してください。';
    Exit;
  end;
  if GetVersionText(AddBackslash(Dir) + 'php\php8ts.dll', 2) <> '{#PhpSeries}' then
  begin
    Result := 'このインストーラーで更新できるのは、PHP {#PhpSeries} 系の XAMPP（XAMPP {#PhpSeries}.x）です。このフォルダの XAMPP は PHP ' + Php + ' です。' + #13#10#13#10 +
      '{#SeriesGuide}のインストーラーで更新できます。' +
      'それ以外の XAMPP は、別のフォルダに新しく入れてください。';
    Exit;
  end;
  UpdateMode := True;
  UpdateTargetInfo := 'PHP ' + Php + '、Apache ' + GetVersionText(AddBackslash(Dir) + 'apache\bin\httpd.exe', 3);
  if FileExists(AddBackslash(Dir) + 'mysql\bin\mysqld.exe') then
    UpdateTargetInfo := UpdateTargetInfo + '、MariaDB ' + GetVersionText(AddBackslash(Dir) + 'mysql\bin\mysqld.exe', 3);
end;

{ この XAMPP の Apache、MySQL、PHP が動いていれば、そのプログラムの名前を返す（なければ空）。
  権限の都合で場所を読めない Apache や MySQL（サービスとして動いているものなど）も、止めてもらう }
function GetRunningPrograms(const Dir: String): String;
var
  Locator, Service, Processes, Process: Variant;
  I: Integer;
  Name, Path, Prefix: String;
begin
  Result := '';
  Prefix := Lowercase(AddBackslash(Dir));
  try
    Locator := CreateOleObject('WbemScripting.SWbemLocator');
    Service := Locator.ConnectServer('.', 'root\CIMV2');
    Processes := Service.ExecQuery('SELECT Name, ExecutablePath FROM Win32_Process WHERE Name = ''httpd.exe'' OR ' +
      'Name = ''mysqld.exe'' OR Name = ''mariadbd.exe'' OR Name = ''php.exe'' OR Name = ''php-cgi.exe''');
    for I := 0 to Processes.Count - 1 do
    begin
      Process := Processes.ItemIndex(I);
      Name := Lowercase(Process.Name);
      Path := '';
      if not VarIsNull(Process.ExecutablePath) then
        Path := Lowercase(Process.ExecutablePath);
      if (Pos(Prefix, Path) = 1) or ((Path = '') and ((Name = 'httpd.exe') or (Name = 'mysqld.exe') or (Name = 'mariadbd.exe'))) then
        if Pos(Name, Result) = 0 then
          Result := Result + ' ' + Name;
    end;
  except
    Log('動作中のプログラムを確認できませんでした: ' + GetExceptionMessage);
  end;
  Result := Trim(Result);
end;

function RunningProgramsMessage(const Running: String): String;
begin
  Result := 'この XAMPP の Apache や MySQL が動いています（' + Running + '）。' + #13#10 +
    'XAMPP コントロールパネルで Apache と MySQL を Stop してください（サービスとして登録している場合は、サービスも停止してください）。';
end;

function NextButtonClick(CurPageID: Integer): Boolean;
var
  Message, Running: String;
begin
  Result := True;
  if CurPageID <> wpSelectDir then
    Exit;
  Message := CheckInstallDir(WizardDirValue);
  if Message <> '' then
  begin
    SuppressibleMsgBox(Message, mbError, MB_OK, IDOK);
    Result := False;
    Exit;
  end;
  if not UpdateMode then
    Exit;
  Result := SuppressibleMsgBox('このフォルダには XAMPP があります（' + UpdateTargetInfo + '）。' + #13#10#13#10 +
    'この XAMPP を更新しますか？' + #13#10 +
    'htdocs、設定（php.ini など）、データベースのデータはそのまま残し、入れ替える部品はバックアップを取ってから更新します。',
    mbConfirmation, MB_YESNO, IDYES) = IDYES;
  if not Result then
    Exit;
  // 動いている Apache や MySQL があれば、止めてもらってからもう一度確かめる
  Running := GetRunningPrograms(WizardDirValue);
  while Running <> '' do
  begin
    if SuppressibleMsgBox(RunningProgramsMessage(Running) + #13#10#13#10 + '止めたら「再試行」を押してください。',
      mbError, MB_RETRYCANCEL, IDCANCEL) <> IDRETRY then
    begin
      Result := False;
      Exit;
    end;
    Running := GetRunningPrograms(WizardDirValue);
  end;
end;

{ 更新のときは、部品とスタートメニューなどを選ぶページは使わない }
function ShouldSkipPage(PageID: Integer): Boolean;
begin
  Result := UpdateMode and ((PageID = wpSelectComponents) or (PageID = wpSelectTasks));
end;

function UpdateReadyMemo(Space, NewLine, MemoUserInfoInfo, MemoDirInfo, MemoTypeInfo, MemoComponentsInfo, MemoGroupInfo, MemoTasksInfo: String): String;
begin
  if UpdateMode then
  begin
    Result := '既存の XAMPP を更新します:' + NewLine + Space + ExpandConstant('{app}') + NewLine + Space + UpdateTargetInfo + NewLine + NewLine +
      '更新のしかた:' + NewLine +
      Space + '入れ替える部品は、XAMPP のフォルダにバックアップを取ってから更新します（php_backup_* など）。' + NewLine +
      Space + 'htdocs、設定（php.ini、httpd.conf、my.ini など）、データベースのデータはそのまま残します。' + NewLine +
      Space + '元に戻すときは、xampp-security-update\update-xampp.bat -Restore を実行します。';
    Exit;
  end;
  Result := MemoDirInfo;
  if MemoTypeInfo <> '' then
    Result := Result + NewLine + NewLine + MemoTypeInfo;
  if MemoComponentsInfo <> '' then
    Result := Result + NewLine + NewLine + MemoComponentsInfo;
  if MemoTasksInfo <> '' then
    Result := Result + NewLine + NewLine + MemoTasksInfo;
end;

{ サイレントインストールでも確かめる }
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  Running: String;
begin
  Result := CheckInstallDir(ExpandConstant('{app}'));
  if (Result = '') and UpdateMode then
  begin
    Running := GetRunningPrograms(ExpandConstant('{app}'));
    if Running <> '' then
      Result := RunningProgramsMessage(Running) + #13#10 + '止めてから、このセットアップをもう一度実行してください。';
  end;
end;

{ 以前このインストーラー（同じ AppId）で入れたフォルダか }
function IsOurInstall(const Dir: String): Boolean;
var
  Key, Location: String;
begin
  Result := False;
  Key := 'Software\Microsoft\Windows\CurrentVersion\Uninstall\' + '{' + '{#AppGuid}' + '}_is1';
  if RegQueryStringValue(HKCU, Key, 'InstallLocation', Location) then
    if CompareText(RemoveBackslash(Location), RemoveBackslash(Dir)) = 0 then
      Result := True;
  if not Result and RegQueryStringValue(HKLM, Key, 'InstallLocation', Location) then
    if CompareText(RemoveBackslash(Location), RemoveBackslash(Dir)) = 0 then
      Result := True;
end;

// 公式の XAMPP など、ほかの方法で入れた XAMPP を更新したときは、アンインストーラーを登録しない
// （登録すると、アンインストールのときに、その XAMPP の証明書などを消してしまう）
function IsUninstallable: Boolean;
begin
  Result := (not UpdateMode) or IsOurInstall(ExpandConstant('{app}'));
end;

function RunHidden(const FileName, Params, WorkDir: String): Boolean;
var
  ResultCode: Integer;
begin
  Result := Exec(FileName, Params, WorkDir, SW_HIDE, ewWaitUntilTerminated, ResultCode) and (ResultCode = 0);
  if not Result then
    Log(Format('失敗しました（終了コード %d）: %s %s', [ResultCode, FileName, Params]));
end;

{ localhost 用の自己署名証明書を、この PC だけの鍵で作る }
function CreateCertificate(const App: String): Boolean;
var
  Config: String;
  Lines: TArrayOfString;
begin
  Config := ExpandConstant('{tmp}\openssl.cnf');
  SetArrayLength(Lines, 12);
  Lines[0] := '[req]';
  Lines[1] := 'distinguished_name = dn';
  Lines[2] := 'x509_extensions = v3';
  Lines[3] := 'prompt = no';
  Lines[4] := '[dn]';
  Lines[5] := 'CN = localhost';
  Lines[6] := '[v3]';
  Lines[7] := 'basicConstraints = critical, CA:FALSE';
  Lines[8] := 'keyUsage = critical, digitalSignature, keyEncipherment';
  Lines[9] := 'extendedKeyUsage = serverAuth';
  Lines[10] := 'subjectAltName = DNS:localhost, IP:127.0.0.1';
  Lines[11] := 'subjectKeyIdentifier = hash';
  SaveStringsToFile(Config, Lines, False);
  ForceDirectories(App + '\apache\conf\ssl.crt');
  ForceDirectories(App + '\apache\conf\ssl.key');
  Result := RunHidden(App + '\apache\bin\openssl.exe',
    'req -x509 -newkey rsa:2048 -sha256 -days 3650 -nodes -config "' + Config + '"' +
    ' -keyout "' + App + '\apache\conf\ssl.key\server.key" -out "' + App + '\apache\conf\ssl.crt\server.crt"', App);
end;

{ インストール先を、インストールしたユーザー・SYSTEM・Administrators だけが変更できるようにする。
  C:\ の直下に作ったフォルダは、既定では Authenticated Users（ほかのユーザー）も変更でき、
  XAMPP のプログラムを書き換えられてしまう。子のファイルとフォルダには継承で反映される。 }
function RestrictAccess(const App: String): Boolean;
var
  User: String;
begin
  User := GetUserNameString;
  if GetEnv('USERDOMAIN') <> '' then
    User := GetEnv('USERDOMAIN') + '\' + User;
  Result := RunHidden(ExpandConstant('{sys}\icacls.exe'),
    '"' + App + '" /inheritance:r /grant:r "*S-1-5-18:(OI)(CI)F" "*S-1-5-32-544:(OI)(CI)F" "' + User + ':(OI)(CI)F" /Q', App);
end;

// 同梱の更新スクリプト（xampp-security-update\update-xampp.ps1）で、既存の XAMPP を更新する。
// 画面に出したものは xampp-security-update\update-<日時>.log にも残す。
procedure RunXamppUpdate(const App: String);
var
  Kit, Files, Params: String;
  Show: Integer;
begin
  Kit := App + '\xampp-security-update';
  Files := ExpandConstant('{tmp}\xampp-update-files');
  UpdateLogFile := Kit + '\update-' + GetDateTimeString('yyyymmdd-hhnnss', #0, #0) + '.log';
  WizardForm.StatusLabel.Caption := 'XAMPP の部品を更新しています（数分かかります。表示される画面は閉じないでください）...';
  Params := '-NoProfile -ExecutionPolicy Bypass -File "' + Kit + '\run-update.ps1" -XamppDir "' + App + '" -FilesDir "' + Files +
    '" -LogFile "' + UpdateLogFile + '"';
  Show := SW_SHOWNORMAL;
  if WizardSilent then
    Show := SW_HIDE;
  if not Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'), Params, Kit, Show, ewWaitUntilTerminated, UpdateExitCode) then
    UpdateExitCode := -1;
  // 試験（tests\smoke-test.ps1 -UpdateSetup）がセットアップのログから読むので、英語で書く
  Log(Format('XAMPP update: exit code %d, log %s', [UpdateExitCode, UpdateLogFile]));
  // 部品の入れ替えが途中で失敗したときは、更新スクリプトがその部品を元に戻すが、入れ替えたあとの確認で
  // 問題が見つかったときは入れ替えたままになる。どちらの場合も -Restore で更新前に戻せる
  if UpdateExitCode <> 0 then
    SuppressibleMsgBox('XAMPP の更新の途中で問題がありました（終了コード ' + IntToStr(UpdateExitCode) + '）。詳しくは次のログを見てください。' + #13#10 +
      UpdateLogFile + #13#10#13#10 +
      '更新前の状態に戻すときは、' + Kit + '\update-xampp.bat -Restore を実行してください。',
      mbError, MB_OK, IDOK);
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  App: String;
begin
  if CurStep <> ssPostInstall then
    Exit;
  App := ExpandConstant('{app}');
  if UpdateMode then
  begin
    RunXamppUpdate(App);
    Exit;
  end;

  { XAMPP 標準の手順（setup_xampp.bat と同じ）で、設定ファイルのパスをインストール先に書き換える }
  WizardForm.StatusLabel.Caption := '設定ファイルのパスをインストール先に合わせています...';
  if not RunHidden(App + '\php\php.exe', '-n -d output_buffering=0 install\install.php', App) then
    SuppressibleMsgBox('設定ファイルのパスを書き換えられませんでした。インストール先の setup_xampp.bat を実行してください。', mbError, MB_OK, IDOK);

  WizardForm.StatusLabel.Caption := 'HTTPS 用の証明書を作っています...';
  if not CreateCertificate(App) then
    SuppressibleMsgBox('HTTPS 用の証明書を作れませんでした。このままでは Apache が起動しないため、apache\makecert.bat で証明書を作ってください。', mbError, MB_OK, IDOK);

  { すべてのユーザー向けにインストールしたとき（管理者モード）は、共用を前提に、継承したアクセス権のままにする }
  if not IsAdminInstallMode then
  begin
    WizardForm.StatusLabel.Caption := 'インストール先のアクセス権を設定しています...';
    if not RestrictAccess(App) then
      SuppressibleMsgBox('インストール先のアクセス権を設定できませんでした。同じ PC のほかのユーザーも、インストール先のファイルを変更できる状態です。', mbInformation, MB_OK, IDOK);
  end;
end;

procedure CurPageChanged(CurPageID: Integer);
var
  Kit: String;
  Delta: Integer;
begin
  if (CurPageID <> wpFinished) or not UpdateMode then
    Exit;
  Kit := ExpandConstant('{app}') + '\xampp-security-update';
  if UpdateExitCode = 0 then
    WizardForm.FinishedLabel.Caption := 'XAMPP を更新しました。XAMPP コントロールパネルで Apache と MySQL を Start してください。' + #13#10#13#10 +
      '更新の記録: ' + UpdateLogFile + #13#10#13#10 +
      '更新前に戻すときは、' + Kit + '\update-xampp.bat -Restore を実行してください。'
  else
    WizardForm.FinishedLabel.Caption := 'XAMPP の更新の途中で問題がありました。詳しくは更新の記録を見てください。' + #13#10#13#10 +
      '更新の記録: ' + UpdateLogFile + #13#10#13#10 +
      '更新前の状態に戻すときは、' + Kit + '\update-xampp.bat -Restore を実行してください。';
  // このラベルは高さが自動では変わらず、長い文は下が切れる。文に合わせて高さを変え、
  // その下の「XAMPP コントロールパネルを起動する」（下端はページの下に固定）を同じだけ下げる
  Delta := WizardForm.FinishedLabel.AdjustHeight;
  WizardForm.RunList.Top := WizardForm.RunList.Top + Delta;
  WizardForm.RunList.Height := WizardForm.RunList.Height - Delta;
end;

// 更新に失敗したときは、セットアップの終了コードでも知らせる（サイレントインストール用）
function GetCustomSetupExitCode: Integer;
begin
  Result := 0;
  if UpdateMode and (UpdateExitCode <> 0) then
    Result := UpdateFailedExitCode;
end;

function InitializeUninstall(): Boolean;
begin
  Result := SuppressibleMsgBox('アンインストールの前に、XAMPP コントロールパネルで Apache と MySQL を Stop してください。' + #13#10 +
    'htdocs に置いたファイルと、MySQL のデータ（mysql\data）は削除しません。続けますか？',
    mbConfirmation, MB_YESNO, IDYES) = IDYES;
end;
