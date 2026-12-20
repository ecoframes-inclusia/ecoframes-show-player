; EcoFrames Show Player: the Windows installer (P22, a request of 2026-11-05: "make an installer for the
; player to install the complete software on other windows systems"). Inno Setup 6 (6.5 or newer).
;
; package.ps1 compiles it from the checked package folder (the same files as the zip, SHA256SUMS included, with the
; Visual C++ runtime app-local in app\), so the setup and the zip never differ:
;   ISCC.exe /DAppVersion=0.53.1 /DAppCommit=<short sha> /DSourceDir=<package folder> /DOutDir=<folder>
;            /DOutBase=EcoFrames-Show-Player-0.53.1-setup show-player.iss
;
; What it does (the design notes of the player "Installing on another laptop"):
; - for this user without administrator into %LOCALAPPDATA%\Programs\EcoFrames Show Player, or for all users
;   (administrator) into Program Files: Setup's own first question (PrivilegesRequiredOverridesAllowed); on the
;   command line /CURRENTUSER or /ALLUSERS;
; - Start menu (folder EcoFrames, as "Add to Start menu.cmd"): Show Player, Laptop Check, Training, the operator guide;
;   a desktop icon if ticked; Apps & features has the uninstaller;
; - a fixed AppId: a newer setup upgrades in place (the old app\ and licences\ go first, so nothing stale stays);
; - a running Show Player is asked to quit (its own --quit: it asks the operator while a film is loaded or show mode
;   is on); mpv or the encoder left running from this folder are stopped only after a Yes; a silent setup or
;   uninstall never stops anything (it fails and says why);
; - the operator's settings and shows (%LOCALAPPDATA%\EcoFramesShowPlayer) are never touched, not by an upgrade
;   and not by the uninstaller;
; - the last page offers the Laptop Check (the High performance power plan, Inclusia's sound card);
; - English and Greek (Greek.isl: Inno Setup's user-contributed translation for 6.5.0+, jrsoftware/issrc
;   Files/Languages/Unofficial/Greek.isl; Default.isl first, so a message it lacks is English).
; Not signed: Windows SmartScreen warns ("Windows protected your PC": More info > Run anyway).

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef AppCommit
  #define AppCommit "unknown"
#endif
#ifndef SourceDir
  #error Pass the checked package folder: ISCC /DSourceDir=<folder> (app-player\tools\package.ps1 does)
#endif
#ifndef OutDir
  #define OutDir "."
#endif
#ifndef OutBase
  #define OutBase "EcoFrames-Show-Player-" + AppVersion + "-setup"
#endif
#define AppExe "ecoframes_show_player.exe"

[Setup]
; Never change the AppId: it is how a newer setup finds the installed one (and Apps & features' entry).
AppId={{49E6E4A9-E823-4F4C-B0BC-A21725DE4246}
AppName=EcoFrames Show Player
AppVersion={#AppVersion}
AppVerName=EcoFrames Show Player {#AppVersion}
AppPublisher=EcoFrames
AppComments=Show Player {#AppVersion}, commit {#AppCommit}
VersionInfoVersion={#AppVersion}
VersionInfoProductVersion={#AppVersion}
VersionInfoDescription=EcoFrames Show Player {#AppVersion} setup
DefaultDirName={autopf}\EcoFrames Show Player
DefaultGroupName=EcoFrames
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog commandline
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
OutputDir={#OutDir}
OutputBaseFilename={#OutBase}
SetupIconFile=..\..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\app\{#AppExe}
UninstallDisplayName=EcoFrames Show Player
Compression=lzma2/max
SolidCompression=yes
LZMAUseSeparateProcess=yes
WizardStyle=modern
ShowLanguageDialog=yes
; Setup closes the Show Player itself, asking first ([Code]); never Windows' Restart Manager.
CloseApplications=no
RestartApplications=no
SetupLogging=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "greek"; MessagesFile: "compiler:Default.isl,Greek.isl"

[CustomMessages]
english.RunLaptopCheck=Open the EcoFrames Laptop Check now (the High performance power plan, Inclusia's sound card)
greek.RunLaptopCheck=Άνοιγμα του EcoFrames Laptop Check τώρα (σχέδιο ενέργειας Υψηλές επιδόσεις, η κάρτα ήχου του Inclusia)
english.GuideName=EcoFrames Show Player operator guide
greek.GuideName=EcoFrames Show Player οδηγός χειριστή
english.AppRunning=EcoFrames Show Player is running from %1.%n%nSetup asks it to quit, as Ctrl+Q does: while a film is loaded or show mode is on, the player asks you first.%n%nOK = ask it to quit now. Cancel = stop here; nothing is changed.
greek.AppRunning=Το EcoFrames Show Player τρέχει από τον φάκελο %1.%n%nΤο πρόγραμμα εγκατάστασης του ζητά να κλείσει, όπως το Ctrl+Q: όσο μια ταινία είναι φορτωμένη ή η λειτουργία παράστασης είναι ενεργή, το Show Player σας ρωτά πρώτα.%n%nOK = να κλείσει τώρα. Άκυρο = σταματάμε εδώ· τίποτα δεν αλλάζει.
english.StillRunning=EcoFrames Show Player is still running. Quit it yourself (Ctrl+Q), then click Retry.%n%nCancel = stop here; nothing is changed.
greek.StillRunning=Το EcoFrames Show Player τρέχει ακόμη. Κλείστε το εσείς (Ctrl+Q) και πατήστε Επανάληψη.%n%nΆκυρο = σταματάμε εδώ· τίποτα δεν αλλάζει.
english.HelpersRunning=Programs of the Show Player in this folder still run: %1.%n%nThey may show a picture on the projector or send sound to Inclusia (quitting the player leaves mpv running, so the picture is never cut).%n%nYes = stop them now. No = stop here; nothing is changed.
greek.HelpersRunning=Προγράμματα του Show Player από αυτόν τον φάκελο τρέχουν ακόμη: %1.%n%nΜπορεί να δείχνουν εικόνα στον προβολέα ή να στέλνουν ήχο στο Inclusia (όταν κλείνει το Show Player, το mpv μένει, ώστε η εικόνα να μην κόβεται ποτέ).%n%nΝαι = να σταματήσουν τώρα. Όχι = σταματάμε εδώ· τίποτα δεν αλλάζει.
english.SilentBusy=EcoFrames Show Player or its mpv runs from %1; a silent setup never closes it. Quit it and run this again.
greek.SilentBusy=Το EcoFrames Show Player ή το mpv του τρέχει από τον φάκελο %1· μια σιωπηλή εγκατάσταση δεν το κλείνει ποτέ. Κλείστε το και ξεκινήστε την ξανά.
english.Stopped=Stopped: the Show Player still runs; nothing was changed.
greek.Stopped=Σταμάτησε: το Show Player τρέχει ακόμη· τίποτα δεν άλλαξε.
english.NoVulkan=Note: this laptop has no Vulkan driver (System32\vulkan-1.dll, which comes with the graphics driver). The 16-channel mpv for Inclusia's 16-channel card needs it; the normal mpv and the rest of the player do not. Install the laptop maker's graphics driver, then run the Laptop Check.
greek.NoVulkan=Σημείωση: αυτός ο φορητός δεν έχει πρόγραμμα οδήγησης Vulkan (System32\vulkan-1.dll, έρχεται με το πρόγραμμα οδήγησης της κάρτας γραφικών). Το χρειάζεται το mpv 16 καναλιών για την κάρτα 16 καναλιών του Inclusia· το κανονικό mpv και το υπόλοιπο πρόγραμμα όχι. Εγκαταστήστε το πρόγραμμα οδήγησης γραφικών του κατασκευαστή και μετά τρέξτε το Laptop Check.
english.KeptSettings=Your settings and shows (%1) are kept.
greek.KeptSettings=Οι ρυθμίσεις και οι προβολές σας (%1) μένουν.

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[InstallDelete]
; An upgrade: the previous version's program and licence folders go first, so the folder is exactly this version's
; (its SHA256SUMS stays true). Only these two subfolders of the install folder; nothing of the operator's.
Type: filesandordirs; Name: "{app}\app"
Type: filesandordirs; Name: "{app}\licences"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\EcoFrames Show Player"; Filename: "{app}\app\{#AppExe}"; WorkingDir: "{app}\app"
Name: "{group}\EcoFrames Laptop Check"; Filename: "{app}\app\{#AppExe}"; Parameters: "--laptop-check"; WorkingDir: "{app}\app"
Name: "{group}\EcoFrames Training"; Filename: "{app}\app\{#AppExe}"; Parameters: "--training"; WorkingDir: "{app}\app"
Name: "{group}\{cm:GuideName}"; Filename: "{app}\operator-guide.pdf"
Name: "{autodesktop}\EcoFrames Show Player"; Filename: "{app}\app\{#AppExe}"; WorkingDir: "{app}\app"; Tasks: desktopicon

[Run]
Filename: "{app}\app\{#AppExe}"; Parameters: "--laptop-check"; WorkingDir: "{app}\app"; Description: "{cm:RunLaptopCheck}"; Flags: postinstall nowait skipifsilent runasoriginaluser

[Code]
type
  TProc = record
    Pid: Integer;
    Name: String;
    Path: String;
  end;
  TProcList = array of TProc;

{ The processes whose program is in Folder (WMI; another user's or an elevated one shows no path and is left out).
  False: the list could not be read (then Setup goes on; a file in use gets Inno's own Retry / Cancel). }
function ListIn(Folder: String; var List: TProcList): Boolean;
var
  Locator, Service, Items, Item: Variant;
  I, N: Integer;
  P, Name, Prefix: String;
begin
  Result := False;
  SetArrayLength(List, 0);
  Prefix := Lowercase(AddBackslash(Folder));
  try
    Locator := CreateOleObject('WbemScripting.SWbemLocator');
    Service := Locator.ConnectServer('.', 'root\CIMV2');
    Items := Service.ExecQuery('SELECT ProcessId, Name, ExecutablePath FROM Win32_Process');
    N := 0;
    for I := 0 to Items.Count - 1 do
    begin
      Item := Items.ItemIndex(I);
      if not VarIsNull(Item.ExecutablePath) then
      begin
        P := Item.ExecutablePath;
        Name := Item.Name;
        { the uninstaller itself (unins000.exe, or its copy) is never one to close }
        if (Pos(Prefix, Lowercase(P)) = 1) and (Pos('unins', Lowercase(Name)) <> 1) then
        begin
          SetArrayLength(List, N + 1);
          List[N].Pid := Item.ProcessId;
          List[N].Name := Name;
          List[N].Path := P;
          N := N + 1;
        end;
      end;
    end;
    Result := True;
  except
    Log('Could not list the running programs: ' + GetExceptionMessage);
  end;
end;

{ '' when nothing of the Show Player runs from Folder (any more), else why Setup stops. Asks before every step;
  Silent: never closes anything. }
function CloseShowPlayer(Folder: String; Silent: Boolean): String;
var
  List: TProcList;
  I, Rc: Integer;
  AppPath, Helpers: String;
  Asked: Boolean;
begin
  Result := '';
  Asked := False;
  while True do
  begin
    if not ListIn(Folder, List) then
      Exit;
    AppPath := '';
    Helpers := '';
    for I := 0 to GetArrayLength(List) - 1 do
      if CompareText(List[I].Name, '{#AppExe}') = 0 then
        AppPath := List[I].Path
      else
      begin
        if Helpers <> '' then
          Helpers := Helpers + ', ';
        Helpers := Helpers + List[I].Name + ' (' + IntToStr(List[I].Pid) + ')';
      end;
    if (AppPath = '') and (Helpers = '') then
      Exit;
    Log('Running from ' + Folder + ': app=' + AppPath + ' helpers=' + Helpers);
    if Silent then
    begin
      Result := FmtMessage(CustomMessage('SilentBusy'), [Folder]);
      Exit;
    end;
    if AppPath <> '' then
    begin
      if Asked then
      begin
        if MsgBox(CustomMessage('StillRunning'), mbError, MB_RETRYCANCEL) <> IDRETRY then
        begin
          Result := CustomMessage('Stopped');
          Exit;
        end;
      end
      else
      begin
        if MsgBox(FmtMessage(CustomMessage('AppRunning'), [Folder]), mbConfirmation, MB_OKCANCEL) <> IDOK then
        begin
          Result := CustomMessage('Stopped');
          Exit;
        end;
        Asked := True;
        { the app's own --quit: the window's close, as Ctrl+Q; it waits up to 15 s (0 quit, 1 none runs, 2 still runs) }
        Exec(AppPath, '--quit', '', SW_HIDE, ewWaitUntilTerminated, Rc);
        Log('--quit: exit code ' + IntToStr(Rc));
      end;
    end
    else
    begin
      if MsgBox(FmtMessage(CustomMessage('HelpersRunning'), [Helpers]), mbConfirmation, MB_YESNO) <> IDYES then
      begin
        Result := CustomMessage('Stopped');
        Exit;
      end;
      for I := 0 to GetArrayLength(List) - 1 do
      begin
        Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /PID ' + IntToStr(List[I].Pid), '', SW_HIDE, ewWaitUntilTerminated, Rc);
        Log('Stopped ' + List[I].Name + ' (' + IntToStr(List[I].Pid) + ') after Yes: taskkill exit code ' + IntToStr(Rc));
      end;
      Sleep(1000);
    end;
  end;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  Result := CloseShowPlayer(ExpandConstant('{app}'), WizardSilent);
end;

function HasVulkan: Boolean;
begin
  Result := FileExists(ExpandConstant('{sys}\vulkan-1.dll'));
end;

procedure InitializeWizard;
begin
  if not HasVulkan then
    Log('No ' + ExpandConstant('{sys}\vulkan-1.dll') + ': the 16-channel mpv will not start until a graphics driver brings it');
end;

function UpdateReadyMemo(Space, NewLine, MemoUserInfoInfo, MemoDirInfo, MemoTypeInfo, MemoComponentsInfo,
  MemoGroupInfo, MemoTasksInfo: String): String;
begin
  Result := '';
  if MemoDirInfo <> '' then Result := Result + MemoDirInfo + NewLine + NewLine;
  if MemoGroupInfo <> '' then Result := Result + MemoGroupInfo + NewLine + NewLine;
  if MemoTasksInfo <> '' then Result := Result + MemoTasksInfo + NewLine + NewLine;
  Result := Result + FmtMessage(CustomMessage('KeptSettings'), [ExpandConstant('{localappdata}\EcoFramesShowPlayer')]);
  if not HasVulkan then
    Result := Result + NewLine + NewLine + CustomMessage('NoVulkan');
end;

function InitializeUninstall: Boolean;
var
  Why: String;
begin
  Why := CloseShowPlayer(ExpandConstant('{app}'), UninstallSilent);
  Result := Why = '';
  if not Result then
  begin
    Log(Why);
    if not UninstallSilent then
      MsgBox(Why, mbError, MB_OK);
  end;
end;
