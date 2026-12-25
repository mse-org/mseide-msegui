type
 NTSTATUS = longword;

const
 ASFW_ANY = dword(-1);
         //PROCESSINFOCLASS
 ProcessBasicInformation = 0;
 ProcessDebugPort = 7;
 ProcessWow64Information = 26;
 ProcessImageFileName = 27;
 ProcessBreakOnTermination = 29;

var
 AllowSetForegroundWindow: function(dwProcessId: DWORD):WINBOOL; stdcall;

