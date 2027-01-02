; Airclone Windows installer (Inno Setup 6).
;
; Built by CI (release.yml Windows job) and locally with the same command:
;   ISCC /DAppVersion=<x.y.z> [/DSourceDir=<path to Release>] airclone.iss
; -> produces airclone-setup-x64.exe next to this script (OutputDir=.).
;
; Per-user by default (no UAC): lands in %LOCALAPPDATA%\Programs\Airclone, the same
; place the old portable zip was extracted to, so it upgrades cleanly. The Microsoft
; Store installs per-machine via /ALLUSERS (to Program Files) so its package
; validation finds the machine-wide Add/Remove Programs entry — a UAC prompt is
; explicitly allowed for Store installs. The user's config lives under
; %APPDATA%\app.airclone and is never touched by (un)install.

#ifndef AppVersion
  #define AppVersion "0.0.0-dev"
#endif
; Default source = the `flutter build windows --release` output, resolved relative
; to this script: app\windows\installer -> app\build\windows\x64\runner\Release.
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif
#define AppName "Airclone"
#define AppPublisher "Gigaion, LLC"
#define AppExeName "airclone.exe"
; The website for people; the releases stay on GitHub. Only direct downloads use
; this installer: the Microsoft Store gets the MSIX.
#define AppUrl "https://airclone.app/"
#define RepoUrl "https://github.com/GigaionLLC/Airclone"

[Setup]
; Stable AppId — NEVER change it (upgrade detection + the uninstall entry key off
; this GUID). The doubled brace escapes to a literal "{...}" AppId.
AppId={{A44FA56F-0F50-41B9-84FE-BE0085A5AF62}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppPublisher}
AppPublisherURL={#AppUrl}
AppSupportURL={#AppUrl}guide/
AppUpdatesURL={#RepoUrl}/releases
AppComments=All your clouds in one file manager
; Per-user by default (no admin); a running Airclone is closed for the upgrade.
; The Store passes /ALLUSERS to install per-machine (UAC allowed) so a machine-wide
; Add/Remove Programs entry is registered for its package validation.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=commandline dialog
; {autopf} = Program Files when per-machine (/ALLUSERS), else {localappdata}\Programs
; — the latter is exactly the old per-user path, so existing installs still upgrade.
DefaultDirName={autopf}\Airclone
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
DisableDirPage=auto
UninstallDisplayName={#AppName}
UninstallDisplayIcon={app}\{#AppExeName}
OutputDir=.
OutputBaseFilename=airclone-setup-x64
SetupIconFile=..\runner\resources\app_icon.ico
WizardStyle=modern
Compression=lzma2/max
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
; `force` (not `yes`): close a running Airclone — and any rclone.exe still
; holding a file in {app} — WITHOUT prompting. A prompt is invisible in the
; Store's silent install/uninstall, and an un-closed process leaves undeletable
; files behind in {app}, which fails Store policy 10.2.7 (clean removal).
CloseApplications=force
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[InstallDelete]
; Remove exactly the engine files of the two versions dropped after 1.5.0.
; Inno replaces and adds files but does not delete extras, so without these
; the old rclone 1.74.4 and 1.73.5 programs, libraries and licences would stay
; beside the new set. By full name only: never sweep a folder or a pattern.
Type: files; Name: "{app}\engines\rclone-v1.74.4.exe"
Type: files; Name: "{app}\engines\rclone-v1.73.5.exe"
Type: files; Name: "{app}\engines\librclone-v1.74.4.dll"
Type: files; Name: "{app}\engines\librclone-v1.73.5.dll"
Type: files; Name: "{app}\engines\licenses\rclone-v1.74.4.txt"
Type: files; Name: "{app}\engines\licenses\rclone-v1.73.5.txt"

[Files]
; The whole Release tree: airclone.exe + Flutter/plugin DLLs + data\ (and
; librclone.dll when the in-process engine was bundled).
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExeName}"
Name: "{group}\{cm:UninstallProgram,{#AppName}}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Registry]
; "Start Airclone in the tray when I sign in" (#54) is a value the APP writes
; under HKCU\...\Run (windows/runner/flutter_window.cpp). Setup never creates it
; (ValueType: none); this line only removes it on uninstall, so no sign-in
; entry outlives the program it starts.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "Airclone"; Flags: uninsdeletevalue dontcreatekey

[Run]
Filename: "{app}\{#AppExeName}"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
; CLEAN REMOVAL (Microsoft Store policy 10.2.7). Inno only deletes what it logged
; at install time, so anything that appears in {app} afterwards is left behind —
; and certification failed us on exactly that, finding files still in
; C:\Program Files\Airclone (report 2026-07-29). Sweep the whole install
; directory so nothing can survive, whatever put it there. The running
; uninstaller's own unins000.* are skipped here (locked) and removed by Inno's
; normal self-delete, which then drops the now-empty directory.
; NOTE: {app} only — user data lives outside it and is handled in [Code] below.
Type: filesandordirs; Name: "{app}"

[Code]
// S as a PowerShell expression made of character codes. A path in quotes breaks
// on a quote in it, and PowerShell takes curly ones for quotes too.
function PowerShellText(const S: String): String;
var
  I: Integer;
begin
  Result := '';
  for I := 1 to Length(S) do
  begin
    if I > 1 then
      Result := Result + ',';
    Result := Result + IntToStr(Ord(S[I]));
  end;
  Result := '(-join [char[]](' + Result + '))';
end;

// Windows' own PowerShell by its whole path: the uninstaller can run as
// administrator, and by its name alone another one could be found first.
function PowerShellExe: String;
begin
  Result := ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe');
end;

// Terminate anything still running FROM the install directory, BEFORE the
// uninstaller starts deleting.
//
// CloseApplications=force is a SETUP-time feature. Verified by experiment on
// 2026-07-30 (per-machine install, /VERYSILENT uninstall, full /LOG): the
// uninstall performs NO Restart Manager check at all, so a running airclone.exe
// — or an rclone.exe under {app} — makes its own file undeletable:
//     Deleting file: C:\Program Files\Airclone\rclone.exe
//     Failed to delete the file; it may be in use (32).
//     Failed to delete directory (145).
// [UninstallDelete] cannot help: a sweep still cannot delete a locked file. That
// leftover IS the Store 10.2.7 failure, and a reviewer who uninstalls without
// closing the app hits it every time.
//
// Scoped to {app} BY PATH on purpose. Never kill by image name: the user may run
// their own rclone.exe from anywhere, and a per-user Airclone install can be
// running from %LOCALAPPDATA% at the same time as this per-machine one. Killing
// airclone.exe is normally enough on its own — its rclone children are in a
// kill-on-close job object (rclone/windows_child_job.dart) and die with it — but
// the query covers every process under {app} so a pre-v0.5.5 orphan left by an
// older build is cleaned up too.
//
// Best-effort: PowerShell is present on every supported Windows, `-Command` is
// not subject to script ExecutionPolicy, and any failure just leaves us where we
// were. Nothing here is allowed to block the uninstall.
procedure TerminateProcessesInAppDir;
var
  Params: String;
  ResultCode: Integer;
begin
  // The `unins*` exclusion is NOT optional. Inno's uninstall runs in two phases:
  // unins000.exe in {app} launches a copy of itself from %TEMP% and waits for it.
  // This code runs in that second phase, so an unfiltered "kill everything under
  // {app}" kills the first-phase process that is waiting on us — the uninstall
  // still completes, but the process tree returns **-1 instead of 0**, which any
  // exit-code mapping (the Store's included) reads as a failure. Observed exactly
  // that on 2026-07-30 before this filter was added.
  Params :=
    '-NoProfile -NonInteractive -Command "' +
    'Get-CimInstance Win32_Process | ' +
    'Where-Object { ([string]$_.ExecutablePath).StartsWith(' +
    PowerShellText(ExpandConstant('{app}\')) +
    ', [StringComparison]::OrdinalIgnoreCase) ' +
    '-and $_.Name -notlike ''unins*'' } | ' +
    'ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }"';
  if Exec(PowerShellExe, Params, '', SW_HIDE, ewWaitUntilTerminated, ResultCode) then
    // Handles are released asynchronously after the process dies; give the
    // kernel a moment before the first delete attempt.
    Sleep(750);
end;

function InitializeUninstall(): Boolean;
begin
  TerminateProcessesInAppDir;
  Result := True;
end;

// Offer to remove Airclone's OWN data too, so an uninstall can be complete.
// Deliberately opt-IN and narrowly scoped to two dirs: the app-support one
// (userappdata: the managed engine dir, config backups, shared_preferences) and
// the cache one (localappdata: on-disk thumbnail/preview cache). Both are
// path_provider's <CompanyName>\<ProductName> dirs, taken from the exe's version
// info (see windows/runner/Runner.rc).
// It NEVER touches %APPDATA%\rclone\rclone.conf: that file is rclone's own, is
// shared with the rclone CLI, and holds the user's remotes + OAuth tokens.
// SuppressibleMsgBox returns the IDNO default under /SILENT and /VERYSILENT, so
// the Store's silent uninstall keeps user data untouched and never blocks; only
// an interactive uninstall is asked.
// (Line comments, not brace comments: a brace comment would be terminated early
// by the closing brace of any Inno constant named in it.)
procedure RemoveUserDataIfConfirmed;
var
  Support, Cache: String;
begin
  Support := ExpandConstant('{userappdata}\{#AppPublisher}\{#AppName}');
  Cache := ExpandConstant('{localappdata}\{#AppPublisher}\{#AppName}');
  if not (DirExists(Support) or DirExists(Cache)) then
    exit;
  if SuppressibleMsgBox(
       'Also remove Airclone''s own settings and cached thumbnails?' + #13#10#13#10 +
       'Your rclone remotes (rclone.conf) are NOT touched — keep this data if you '
       + 'plan to reinstall.',
       mbConfirmation, MB_YESNO or MB_DEFBUTTON2, IDNO) <> IDYES then
    exit;
  DelTree(Support, True, True, True);
  DelTree(Cache, True, True, True);
  // Drop the now-empty publisher folder as well; a no-op if anything else is in
  // it (another Gigaion, LLC app).
  RemoveDir(ExpandConstant('{userappdata}\{#AppPublisher}'));
  RemoveDir(ExpandConstant('{localappdata}\{#AppPublisher}'));
end;

// Remove the Windows Scheduled Tasks of THIS copy of Airclone.
//
// A schedule the user set up registers a task under the `Airclone\` folder
// pointing at {app}\airclone.exe --run-task <id>. Uninstalling deletes that exe
// and leaves the registration behind, so Task Scheduler goes on firing it
// forever and logging a failure every time — residue on a machine the user
// believes is clean, and the same class of finding as Store policy 10.2.7.
//
// UNCONDITIONAL, and deliberately not part of the opt-in user-data prompt: the
// data question is "do you want to keep your settings?", whereas a task pointing
// at a deleted executable is not something anyone wants kept.
//
// Only the tasks that start a program in {app}: a portable Airclone uses the
// same folder, and removing its tasks would stop schedules somebody still uses.
// The folder goes only when nothing is left in it. The Microsoft Store copy has
// a folder of its own (`Airclone Store`), which is not touched here.
//
// Verified 2026-09-09 against a real Task Scheduler: a task created under
// `Airclone\` and then put through these two steps leaves neither the task nor
// the folder. The check for {app} is newer than that.
//
// Best-effort like TerminateProcessesInAppDir: SilentlyContinue throughout (the
// folder does not exist unless a schedule was registered), and nothing here may
// block the uninstall. Get-ScheduledTask/Unregister-ScheduledTask ship in-box
// from Windows 8; DeleteFolder drops the now-empty folder, which the cmdlets
// cannot do.
procedure RemoveScheduledTasks;
var
  Params: String;
  ResultCode: Integer;
begin
  Params :=
    '-NoProfile -NonInteractive -Command "' +
    '$ErrorActionPreference = ''SilentlyContinue''; ' +
    'Get-ScheduledTask -TaskPath ''\Airclone\'' | ' +
    'Where-Object { ([string]$_.Actions[0].Execute).StartsWith(' +
    PowerShellText(ExpandConstant('{app}\')) +
    ', [StringComparison]::OrdinalIgnoreCase) } | ' +
    'Unregister-ScheduledTask -Confirm:$false; ' +
    '$s = New-Object -ComObject Schedule.Service; $s.Connect(); ' +
    '$s.GetFolder(''\'').DeleteFolder(''Airclone'', 0)"';
  Exec(PowerShellExe, Params, '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usPostUninstall then
  begin
    // Last line of defence for 10.2.7: if anything at all is still in {app} —
    // a file that was locked on the first pass and has since been released, or
    // something dropped there after install — take it out now. The running
    // unins000.* are skipped (still locked) and Inno's own self-delete removes
    // them plus the directory immediately after this.
    if DirExists(ExpandConstant('{app}')) then
    begin
      TerminateProcessesInAppDir;
      DelTree(ExpandConstant('{app}\*'), False, True, True);
    end;
    // Before the data prompt, and regardless of how it is answered: a task
    // pointing at an executable that no longer exists is residue, not data.
    RemoveScheduledTasks;
    RemoveUserDataIfConfirmed;
  end;
end;
