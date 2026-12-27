{ MSEgui Copyright (c) 1999-2012 by Martin Schreiber

    See the file COPYING.MSE, included in this distribution,
    for details about the copyright.

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
}
unit mseguiintf;
{$warn 5033 on}

{$ifdef FPC}{$mode objfpc}{$h+}{$endif}
{$include msesdl.inc}
interface

uses

 math,mseapplication,msetypes,msegraphutils, msesys,
  mseevent,msepointer,mseguiglob,msegraphics,msebitmap,
 msethread,mseformatstr,msestrings,msesystypes,
 {$ifdef usesdl3}sdl3msegui{$else}{$ifdef usesdl2}sdl2msegui{$endif}{$endif},msesdlgdi,dateutils,msegenericgdi;
 
type
 syseventty = SDL_Event;

const
 wheelstep = 120;
 pixel0 = $000000;   //select colorbackground
 pixel1 = $ffffff;   //select colorforeground
 
{$ifdef FPC}
{$include ../mseguiintf.inc}
{$else}
{$include mseguiintf.inc}
{$endif}

function getapplicationwindow: winidty;
function ismonopixmap(pixmap: pixmapty): boolean;
procedure removemonopixmap(pixmap: pixmapty);
function msedefaultscreenno: integer;
function gui_getrootwindow(id: winidty = 0): winidty;
function msedisplay: pointer;
function gui_getpixel(const id: winidty; const pos: pointty;
                                           out pixel: pixelty): guierrorty;
procedure addmonopixmap(pixmap: pixmapty);

function sdlwindowshape(const awindow: winidty; out w,h: integer): pbyte;
                          //nil if the window has no shape, else w*h bytes,
                          //0 = outside of the shape

var
 mse_shapebmp: tmaskedbitmap;     //image of wo_customshape, set by splash.pas

implementation

uses
 sysutils,mselist,msekeyboard,msebits,msearrayutils,msesysutils,msegui,
 msesysintf1,msedynload;

type

 trayinfoty = record
 end;
 win32windowdty = record
  trayinfo: trayinfoty;
  istaskbar: boolean;
 end;
 win32windowty = record
  case integer of
   0: (d: win32windowdty;);
   1: (_bufferspace: windowpty;);
 end;

 wndextrainfoty = record
  flags: longword;
  stylebackup: longword;
//  l,t,r,b: integer;
 end;
{$ifndef FPC}
 winbool = bool;
{$endif}

const

 widgetclassname = 'msetoplevelwidget';
 childwidgetclassname = 'msechildwidget';
 wndextrabytes = sizeof(wndextrainfoty);

 mouseidletime = 100; //milliseconds
 {
  cursorshapety = (cr_default,cr_none,cr_arrow,cr_cross,cr_wait,cr_ibeam,
             cr_sizever,cr_sizehor,cr_sizebdiag,cr_sizefdiag,cr_sizeall,
             cr_splitv,cr_splith,cr_pointinghand,cr_forbidden,
             cr_topleftcorner,cr_bottomleftcorner,
             cr_bottomrightcorner,cr_toprightcorner,
             cr_res0,cr_res1,cr_res2,cr_res3,cr_res4,cr_res5,cr_res6,cr_res7,
             cr_user);
  }
 {$ifdef FPC}
  IDC_ARROW = pchar(32512);
  IDC_IBEAM = pchar(32513);
  IDC_WAIT = pchar(32514);
  IDC_CROSS = pchar(32515);
  IDC_UPARROW = pchar(32516);
  IDC_SIZE = pchar(32640);
  IDC_ICON = pchar(32641);
  IDC_SIZENWSE = pchar(32642);
  IDC_SIZENESW = pchar(32643);
  IDC_SIZEWE = pchar(32644);
  IDC_SIZENS = pchar(32645);
  IDC_SIZEALL = pchar(32646);
  IDC_NO = pchar(32648);
  IDC_HAND = pchar(32649);
  IDC_APPSTARTING = pchar(32650);
  IDC_HELP = pchar(32651);

  VK_LWIN = 91;
  VK_RWIN = 92;
 {$endif}

  VK_OEM_PLUS = $BB;    // '+' any country
  VK_OEM_COMMA = $BC;   // ',' any country
  VK_OEM_MINUS = $BD;   // '-' any country
  VK_OEM_PERIOD = $BE;  // '.' any coun {$endif}

 standardcursors: array[cursorshapety] of pchar{makeintresource} =
                     (idc_arrow,idc_arrow,idc_arrow,idc_arrow,
                     idc_cross,idc_wait,idc_ibeam,
                     idc_sizens,idc_sizewe,idc_sizenesw,idc_sizenwse,idc_sizeall,
                     idc_arrow,idc_arrow,idc_hand,idc_no,
                     idc_arrow, //cr_drag
                     idc_sizenwse,idc_sizenesw,
                     idc_sizenwse,idc_sizenesw,
                     idc_arrow,idc_arrow,idc_arrow,idc_arrow,
                     idc_arrow,idc_arrow,idc_arrow,idc_arrow,
                     idc_arrow);
{                                       //        |not dest and source
 rasteropty = (  rop_clear,   rop_and,    rop_andnot, rop_copy,
          //          |not source and dest
                 rop_notand,  rop_nop,    rop_xor,    rop_or,
                 rop_nor,     rop_notxor, rop_not,    rop_ornot,
                 rop_notcopy, rop_notor,  rop_nand,   rop_set);

  source   1 1 0 0
  dest     1 0 1 0
  result   x x x x     code = result + 1
  copy     1 1 0 0 + 1 = 13
  and      1 0 0 0 + 1 = 9
  }


 //col0: tagrgbquad = (rgbblue: $ff; rgbgreen: $ff; rgbred: $ff; rgbreserved: $00);
 //col1: tagrgbquad = (rgbblue: 0; rgbgreen: 0; rgbred: 0; rgbreserved: $00);
// col0: tagrgbquad = (rgbblue: 0; rgbgreen: 0; rgbred: 0);
// col1: tagrgbquad = (rgbblue: $ff; rgbgreen: $ff; rgbred: $ff);

 MONITOR_DEFAULTTONULL = 0;
 MONITOR_DEFAULTTOPRIMARY = 1;
 MONITOR_DEFAULTTONEAREST = 2;
 SM_XVIRTUALSCREEN = 76;
 SM_YVIRTUALSCREEN = 77;
 SM_CXVIRTUALSCREEN = 78;
 SM_CYVIRTUALSCREEN = 79;

type
 hmonitor = thandle;
 {tMONITORINFO = record
  cbSize: DWORD ;
  rcMonitor: tRECT  ;
  rcWork: tRECT;
  dwFlags: DWORD;
 end;
 pmonitorinfo = ^tmonitorinfo;}

{$ifdef FPC}
type
  TKeyboardState = array[0..255] of Byte;
{$else}
function GetCharacterPlacementW(DC: HDC; p2: PWideChar; p3, p4: Integer;
  var p5: TGCPResultsw; p6: DWORD): DWORD; stdcall;
    external gdi32 name 'GetCharacterPlacementW';

{$endif}

var

 lastbutton: integer;
 canshutdown: integer;
 //widgetclass: atom;
 //childwidgetclass: atom;
 applicationwindow: winidty;
 desktopwindow: winidty;
 timer: integer;
 mouseidletimer: longword;
 mainthread: longword;
 mousewindow: winidty;
 lastfocuswindow: winidty;
 groupleaderwindow: winidty;
 mousecursor: ptruint;
 keystate: tkeyboardstate;
 charbuffer: msestring;
 shiftstate: shiftstatesty;
 cursors: array[cursorshapety] of longword;

type
 tapplication1 = class(tguiapplication);
 tsimplebitmap1 = class(tsimplebitmap);
 tcanvas1 = class(tcanvas);

type
 sdlpollinfoty = record
  fd: int32;
  events: int32;
  callback: pollcallbackty;
  data: pointer;
 end;

var
 sdlpoll: array of sdlpollinfoty;

function gui_addpollfd(var id: int32; const afd: int32;
                           const aflags: pollflagsty;
                                const acallback: pollcallbackty = nil;
                                      const adata: pointer = nil): guierrorty;
begin
 result:= gue_ok;
 setlength(sdlpoll,length(sdlpoll)+1);
 id:= high(sdlpoll);
 with sdlpoll[id] do begin
  fd:= afd;
  events:= int32(aflags * [pf_in,pf_pri,pf_out]);
  callback:= acallback;
  data:= adata;
 end;
end;

function gui_removepollfd(const id: int32): guierrorty;
var
 i: integer;
begin
 if (id < 0) or (id > high(sdlpoll)) then begin
  result:= gue_index;
 end
 else begin
  for i:= id to high(sdlpoll)-1 do begin
   sdlpoll[i]:= sdlpoll[i+1];       // later ids shift down, as on Linux
  end;
  setlength(sdlpoll,high(sdlpoll));
  result:= gue_ok;
 end;
end;

function gui_setpollfdactive(const id: int32;
                       const aactive: boolean): guierrorty;
begin
 if (id < 0) or (id > high(sdlpoll)) then begin
  result:= gue_index;
 end
 else begin
  with sdlpoll[id] do begin
   if (fd >= 0) xor aactive then begin
    if fd = 0 then begin
     fd:= minint;
    end
    else begin
     if fd = minint then begin
      fd:= 0;
     end
     else begin
      fd:= -fd;
     end;
    end;
   end;
  end;
  result:= gue_ok;
 end;
end;

{$ifdef FPC}
{function GetNextWindow(winidty: winidty; uCmd: UINT): winidty; stdcall;
             external user32 name 'GetWindow';
function winScrollWindowEx(winidty: winidty; dx, dy: Integer;
             prcScroll, prcClip: PRect;
             hrgnUpdate: HRGN; prcUpdate: PRect; flags: UINT): BOOL; stdcall;
             external user32 name 'ScrollWindowEx';

function PeekMessage(var lpMsg: TMsg; winidty: winidty;
  wMsgFilterMin, wMsgFilterMax, wRemoveMsg: UINT): BOOL; stdcall;
             external user32 name 'PeekMessageA';
function TranslateMessage(const lpMsg: TMsg): BOOL; stdcall;
             external user32 name 'TranslateMessage';
function DispatchMessage(const lpMsg: TMsg): Longint; stdcall;
             external user32 name 'DispatchMessageA';}
{$endif}

{function GetMonitorInfo(hmomitor: hmonitor; lpmu: pmonitorinfo): BOOL; stdcall;
             external user32 name 'GetMonitorInfoA';
function MonitorFromWindow(winidty: winidty; dwFlags: DWORD): HMONITOR; stdcall;
             external user32 name 'MonitorFromWindow';}

//type
{$ifndef FPC}
 //POINT = tpoint;
 //RECT = trect;
 {$endif}
 {HIMC = DWORD;
 tagCOMPOSITIONFORM = record
  dwStyle: DWORD;
  ptCurrentPos: POINT;
  rcArea: RECT;
 end;
 COMPOSITIONFORM = tagCOMPOSITIONFORM;
 PCOMPOSITIONFORM = ^COMPOSITIONFORM;
 NPCOMPOSITIONFORM = ^COMPOSITIONFORM;
 LPCOMPOSITIONFORM = ^COMPOSITIONFORM;}

const
// bit field for IMC_SETCOMPOSITIONWINDOW, IMC_SETCANDIDATEWINDOW
      CFS_DEFAULT                     = $0000;
      CFS_RECT                        = $0001;
      CFS_POINT                       = $0002;
      CFS_FORCE_POSITION              = $0020;
      CFS_CANDIDATEPOS                = $0040;
      CFS_EXCLUDE                     = $0080;

var
 hasimm32: boolean;

function getapplicationwindow: winidty;
begin
 result:= applicationwindow;
end;


function checkshellinterface: guierrorty;
begin
 result:= gue_ok;
end;


function gui_sethighrestimer(const avalue: boolean): guierrorty;
begin
 result:= gue_ok;
end;

function gui_grouphideminimizedwindows: boolean;
begin
 result:= true;
end;

function gui_setimefocus(var awindow: windowty): guierrorty;
begin
 result:= gue_ok;
end;

function gui_unsetimefocus(var awindow: windowty): guierrorty;
begin
 result:= gue_ok;
end;

function gui_regiontorects(const aregion: regionty): rectarty;
begin
 result:= gdi_regiontorects(aregion);
end;

function gui_getdefaultfontnames: defaultfontnamesty;
begin
 result:= sdlgetdefaultfontnames;
end;

function gui_canstackunder: boolean;
begin
 result:= true;
end;

procedure gui_cancelshutdown;
begin
 if canshutdown <> 0 then begin
  tapplication1(application).exitloop;
 end;
 canshutdown:= 0;
end;

function gui_copytoclipboard(const value: msestring): guierrorty;
var
 s: ansistring;
begin
 result:= gue_clipboard;
 s:= stringtoutf8ansi(value);          // UTF-16 -> UTF-8
 SDL_SetClipboardText(pchar(s));
 result:= SDL_CheckError('copytoclipboard');
end;

function gui_canpastefromclipboard(): boolean;
begin
 result:= SDL_HasClipboardText;
 SDL_CheckError('canpastefromclipboard');
end;

function gui_pastefromclipboard(out value: msestring): guierrorty;
var
 po: pchar;
begin
 result:= gue_clipboard;
 value:= '';
 po:= pchar(SDL_GetClipboardText);
 if po <> nil then begin
  value:= utf8tostring(po,length(po));  // UTF-8 -> UTF-16
 end;
 result:= SDL_CheckError('pastefromclipboard');
end;

function gui_getwindowsize(id: winidty): windowsizety;
var
 flag: SDL_WindowFlags;
begin
 flag:= SDL_GetWindowFlags(id);
 if (flag and SDL_WINDOW_MINIMIZED) <> 0 then begin
  result:= wsi_minimized;
 end
 else if (flag and SDL_WINDOW_MAXIMIZED) <> 0 then begin
  result:= wsi_maximized;
 end
 else if (flag and SDL_WINDOW_FULLSCREEN) <> 0 then begin
  result:= wsi_fullscreen;
 end
 else begin
  result:= wsi_normal;
 end;
end;

function gui_getwindowdesktop(const id: winidty): integer;
begin
 result:= 0; //todo
end;

function iswindowvisible(id: winidty): boolean;
var
 aflag: SDL_WindowFlags;
begin
 aflag:= SDL_GetWindowFlags(id);
 result:= not (SDL_WINDOW_HIDDEN=aflag);
end;

function gui_windowvisible(id: winidty): boolean;
begin
 result:= iswindowvisible(id);
end;

var
 hintwindows: array of winidty;   //wo_popup windows (hints, menus)

procedure addhintwindow(const id: winidty);
begin
 setlength(hintwindows,length(hintwindows)+1);
 hintwindows[high(hintwindows)]:= id;
end;

function ishintwindow(const id: winidty): boolean;
var
 i: integer;
begin
 result:= false;
 for i:= 0 to high(hintwindows) do begin
  if hintwindows[i] = id then begin
   result:= true;
   break;
  end;
 end;
end;

procedure delhintwindow(const id: winidty);
var
 i: integer;
begin
 for i:= high(hintwindows) downto 0 do begin
  if hintwindows[i] = id then begin
   hintwindows[i]:= hintwindows[high(hintwindows)];
   setlength(hintwindows,high(hintwindows));
  end;
 end;
end;

procedure sdlshowwindow(const id: winidty);
begin
{$if defined(usesdl2) and defined(mswindows)}
 if ishintwindow(id) then begin
  //SDL2 on Windows ignores SDL_WINDOW_TOOLTIP and activates a window when it
  //is shown. The hint took the focus from the main window, MSEgui saw
  //leave window and closed the hint again at once (flash). The hint is
  //only set while the hint window is shown.
  SDL_SetHint('SDL_WINDOW_NO_ACTIVATION_WHEN_SHOWN','1');
  SDL_ShowWindow(id);
  SDL_SetHint('SDL_WINDOW_NO_ACTIVATION_WHEN_SHOWN','0');
  exit;
 end;
{$endif}
 SDL_ShowWindow(id);
end;

function gui_setwindowstate(id: winidty; size: windowsizety;
                            visible: boolean): guierrorty;
var
 flags: SDL_WindowFlags;
begin
 result:= gue_ok;
 flags:= SDL_GetWindowFlags(id);
 case size of
  wsi_normal: begin
   // only map/restore the window if it is not already visible and normal
   // windows are created hidden: show only the ones that must be visible
   if visible and (((flags and SDL_WINDOW_SHOWN) = 0) or
        ((flags and (SDL_WINDOW_MINIMIZED or SDL_WINDOW_MAXIMIZED)) <> 0)) then begin
    sdlshowwindow(id);
   end;
  end;
  wsi_minimized: SDL_MinimizeWindow(id);
  wsi_maximized: SDL_MaximizeWindow(id);
  wsi_fullscreen: SDL_SetWindowFullscreen(id,true);
  wsi_fullscreenvirt: SDL_SetWindowFullscreen(id,true);
 end;
 result:= SDL_CheckError('setwindowstate');
end;

type
 winposinfoty = record
  id: winidty;
  parent: winidty;       //0 = no popup
  x,y: integer;          //MSEgui screen coordinates
 end;

var
 waylandmode: boolean;   //SDL driver is wayland
 waylandsdl2: boolean;   //SDL2 on wayland: SDL knows no window positions
 sdl2popupmode: integer;  //MSESDL2POPUP: 0 = off, 1 = menus, 2 = menus+hints
 winposs: array of winposinfoty;

function findwinpos(const id: winidty): integer;
var
 i: integer;
begin
 result:= -1;
 for i:= 0 to high(winposs) do begin
  if winposs[i].id = id then begin
   result:= i;
   break;
  end;
 end;
end;

procedure setwinpos(const id: winidty; const x,y: integer;
                                              const aparent: winidty);
var
 i: integer;
begin
 i:= findwinpos(id);
 if i < 0 then begin
  i:= length(winposs);
  setlength(winposs,i+1);
  winposs[i].id:= id;
  winposs[i].parent:= aparent;
 end;
 winposs[i].x:= x;
 winposs[i].y:= y;
end;

function getwinpos(const id: winidty; out x,y: integer): boolean;
var
 i: integer;
begin
 x:= 0;
 y:= 0;
 i:= findwinpos(id);
 result:= i >= 0;
 if result then begin
  x:= winposs[i].x;
  y:= winposs[i].y;
 end;
end;

procedure delwinpos(const id: winidty);
var
 i,j: integer;
begin
 for i:= high(winposs) downto 0 do begin
  if (winposs[i].id = id) or (winposs[i].parent = id) then begin
   j:= high(winposs);
   winposs[i]:= winposs[j];
   setlength(winposs,j);
  end;
 end;
end;

function gui_getpointerpos: pointty;
var
 x,y: integer;
 rect1: rectty;
begin
 x:= 0;
 y:= 0;
 if waylandmode then begin
  // Wayland: SDL knows only the position in the window with the pointer
  SDL_GetMouseState(@x,@y);
  if mousewindow <> 0 then begin
   gui_getwindowrect(mousewindow,rect1);
   x:= x + rect1.x;
   y:= y + rect1.y;
  end;
 end
 else begin
  SDL_GetGlobalMouseState(@x,@y);   // screen coordinates
 end;
 SDL_CheckError('getpointerpos');
 result.x:= x;
 result.y:= y;
end;

function gui_setpointerpos(const pos: pointty): guierrorty;
begin
 result:= gue_mousepos;
 SDL_WarpMouseInWindow(mousewindow,pos.x,pos.y);
 result:= SDL_CheckError('setpointerpos');
end;

function gui_movepointer(const dist: pointty): guierrorty;
var
 x,y: integer;
begin
 result:= gue_mousepos;
 SDL_GetMouseState(@x,@y);
 SDL_WarpMouseInWindow(mousewindow,x+dist.x,y+dist.y);
 result:= SDL_CheckError('movepointer');
end;
function gui_grabpointer(id: winidty): guierrorty;
begin
 if sdldebug then begin
  writeln('GRAB win=',ptruint(id));
  flush(output);
 end;
 SDL_CaptureMouse(1);       // keep receiving mouse events outside the window
 SDL_ClearError;            // not every platform supports it, ignore the error
 result:= gue_ok;
end;

function gui_ungrabpointer: guierrorty;
begin
 if sdldebug then begin
  writeln('UNGRAB');
  flush(output);
 end;
 SDL_CaptureMouse(0);
 SDL_ClearError;
 result:= gue_ok;
end;

function gui_createpixmap(const size: sizety; winid: winidty = 0;
                          monochrome: boolean = false;
                          copyfrom: pixmapty = 0): pixmapty;
             //copyfrom does not work if selected in dc!
begin
 //create surface
 result:= SDL_CreateRGBSurface(0,size.cx,size.cy,32,0,0,0,0);
 SDL_CheckError('createpixmap');
end;
{
function gui_createbitmapfromdata(const size: sizety; datapo: pbyte;
             msbitfirst: boolean = false; dwordaligned: boolean = false;
             bottomup: boolean = false): pixmapty;
var
 po1,po2: pbyte;
 bytesperline: integer;
 int1,int2,int3: integer;
begin
 result:= SDL_CreateRGBSurfaceFrom(datapo,size.cx,size.cy,32,0,0,0,0,0);
 SDL_CheckError('createpixmapfromdata');
end;
}
function gui_freepixmap(pixmap: pixmapty): gdierrorty;
begin
 removemonopixmap(pixmap);
 SDL_FreeSurface(pixmap);
 SDL_CheckError('freepixmap');
end;

function gui_getpixmapinfo(var info: pixmapinfoty): gdierrorty;
begin
 with info do begin
  if handle = 0 then begin
   result:= gde_pixmap;
  end else begin
   result:= gde_ok;
   size.cx:= CSDL_Surface(handle)^.w;
   size.cy:= CSDL_Surface(handle)^.h;
   depth:= CSDL_Surface(handle)^.pitch;
  end;
 end;
end;

var
 imagememalloc: integer;

function gui_allocimagemem(length: integer): plongwordaty;
begin
 if length = 0 then begin
  result:= nil;
 end
 else begin
  getmem(result,length * sizeof(longword));
 end;
end;

procedure gui_freeimagemem(data: plongwordaty);
begin
 freemem(data);
end;

const
 monomsbfirst = false;   // bit order of mono data: flip if arrows are mirrored
 monoinvert = false;     // polarity of mono data: flip if arrows are inverted

function gui_pixmaptoimage(pixmap: pixmapty; out image: imagety;
                                       gchandle: longword): gdierrorty;
var
 sp: CSDL_Surface;
 y: integer;
begin
 sp:= CSDL_Surface(ptruint(pixmap));
  if (pixmap = 0) or (sp^.pixels = nil) or (sp^.w <= 0) or (sp^.h <= 0) then begin
  result:= gde_pixmap;
  exit;
 end;
 image.kind:= bmk_rgb;
 image.bgr:= false;
 image.size.cx:= sp^.w;
 image.size.cy:= sp^.h;
 image.linelength:= sp^.w;               // longwords per row
 image.linebytes:= sp^.w*4;
 image.length:= sp^.w*sp^.h;             // longwords in total
 image.pixels:= gui_allocimagemem(image.length);   // owned by MSEgui
 for y:= 0 to sp^.h-1 do begin
  move(pointer(ptruint(sp^.pixels) + ptruint(y*sp^.pitch))^,
       pointer(ptruint(image.pixels) + ptruint(y*image.linebytes))^,
       image.linebytes);
 end;
 result:= gde_ok;
 SDL_CheckError('pixmatoimage');
end;

var
 monopixmaps: array of ptruint;

procedure addmonopixmap(pixmap: pixmapty);
begin
 setlength(monopixmaps,length(monopixmaps)+1);
 monopixmaps[high(monopixmaps)]:= ptruint(pixmap);
end;

procedure removemonopixmap(pixmap: pixmapty);
var
 i: integer;
begin
 for i:= 0 to high(monopixmaps) do begin
  if monopixmaps[i] = ptruint(pixmap) then begin
   monopixmaps[i]:= monopixmaps[high(monopixmaps)];
   setlength(monopixmaps,high(monopixmaps));
   break;
  end;
 end;
end;

function ismonopixmap(pixmap: pixmapty): boolean;
var
 i: integer;
begin
 result:= false;
 for i:= 0 to high(monopixmaps) do begin
  if monopixmaps[i] = ptruint(pixmap) then begin
   result:= true;
   break;
  end;
 end;
end;

function gui_imagetopixmap(const image: imagety; out pixmap: pixmapty;
                           gchandle: longword): gdierrorty;
var
 sp: CSDL_Surface;
 x,y,lb: integer;
 src: pbyte;
 srcl: PLongword;
 dst: PLongword;
 b: byte;
 bit: boolean;
 rmask,bmask: longword;
begin
 result:= gde_pixmap;
 if image.bgr then begin
  rmask:= $000000FF;
  bmask:= $00FF0000;
 end
 else begin
  rmask:= $00FF0000;
  bmask:= $000000FF;
 end;
 pixmap:= SDL_CreateRGBSurface(0,image.size.cx,image.size.cy,32,
                                      rmask,$0000FF00,bmask,$FF000000);

 if image.kind = bmk_mono then addmonopixmap(pixmap);

 if pixmap = 0 then begin
  SDL_CheckError('imagetopixmap');
  exit;
 end;
 sp:= CSDL_Surface(ptruint(pixmap));
 lb:= image.linebytes;
 for y:= 0 to image.size.cy-1 do begin
  src:= pbyte(ptruint(image.pixels) + ptruint(y*lb));
  dst:= PLongword(ptruint(sp^.pixels) + ptruint(y*sp^.pitch));
  case image.kind of
   bmk_rgb: begin
    srcl:= PLongword(src);
    for x:= 0 to image.size.cx-1 do begin
     dst^:= srcl^ or $FF000000;
     inc(srcl);
     inc(dst);
    end;
   end;
   bmk_gray: begin
    for x:= 0 to image.size.cx-1 do begin
     b:= src^;
     dst^:= $FF000000 or (longword(b) shl 16) or (longword(b) shl 8) or b;
     inc(src);
     inc(dst);
    end;
   end;
   bmk_mono: begin
    for x:= 0 to image.size.cx-1 do begin
     b:= pbyte(ptruint(src) + ptruint(x shr 3))^;
     if monomsbfirst then begin
      bit:= ((b shr (7 - (x and 7))) and 1) <> 0;
     end
     else begin
      bit:= ((b shr (x and 7)) and 1) <> 0;
     end;
     if bit <> monoinvert then begin
      dst^:= $FFFFFFFF;
     end
     else begin
      dst^:= $FF000000;
     end;
     inc(dst);
    end;
   end;
  end;
 end;
 SDL_CheckError('imagetopixmap');
 result:= gde_ok;
end;

function gui_createbitmapfromdata(const size: sizety; datapo: pbyte;
             msbitfirst: boolean = false; dwordaligned: boolean = false;
             bottomup: boolean = false): pixmapty;
var
 sp: CSDL_Surface;
 x,y,bytesperline,srcy: integer;
 src: pbyte;
 dst: PLongword;
 b: byte;
 bit: boolean;
begin
 result:= SDL_CreateRGBSurface(0,size.cx,size.cy,32,
                  $00FF0000,$0000FF00,$000000FF,$FF000000);
 if result = 0 then begin
  SDL_CheckError('createpixmapfromdata');
  exit;
 end;
 sp:= CSDL_Surface(ptruint(result));
 if dwordaligned then begin
  bytesperline:= ((size.cx + 31) div 32) * 4;
 end
 else begin
  bytesperline:= (size.cx + 7) div 8;
 end;
 for y:= 0 to size.cy-1 do begin
  if bottomup then begin
   srcy:= size.cy - 1 - y;
  end
  else begin
   srcy:= y;
  end;
  src:= pbyte(ptruint(datapo) + ptruint(srcy*bytesperline));
  dst:= PLongword(ptruint(sp^.pixels) + ptruint(y*sp^.pitch));
  for x:= 0 to size.cx-1 do begin
   b:= pbyte(ptruint(src) + ptruint(x shr 3))^;
   if msbitfirst then begin
    bit:= ((b shr (7 - (x and 7))) and 1) <> 0;
   end
   else begin
    bit:= ((b shr (x and 7)) and 1) <> 0;
   end;
   if bit then begin
    dst^:= $FFFFFFFF;
   end
   else begin
    dst^:= $FF000000;
   end;
   inc(dst);
  end;
 end;
 addmonopixmap(result);
 SDL_CheckError('createpixmapfromdata');
end;
//

function gui_setwindowfocus(id: winidty): guierrorty;
begin
 result:= gue_windowfocus;
 SDL_ShowWindow(id);
 result:= SDL_CheckError('setwindowfocus');

end;



function gui_setappfocus(id: winidty): guierrorty;
begin
 result:= gue_windowfocus;
 SDL_ShowWindow(id);
 result:= SDL_CheckError('setappfocus');
end;

function gui_minimizeapplication: guierrorty;
begin
 SDL_MinimizeWindow(applicationwindow);
 result:= SDL_CheckError('miniizeapplication');
end;

const
 curwidth = 32;
 curheight = 32;
 curlength = ((curwidth+15) div 16)*2*curheight;
 curdragxor: array[0..curlength-1] of byte =
 (
      $00,$00,$00,$00,
      $40,$00,$00,$00,
      $60,$00,$00,$00,
      $70,$00,$00,$00,
      $78,$00,$00,$00,
      $7c,$00,$00,$00,
      $7e,$00,$00,$00,
      $7f,$00,$00,$00,
      $7f,$80,$00,$00,
      $7f,$80,$00,$00,
      $7f,$00,$00,$00,
      $7e,$00,$00,$00,
      $6e,$00,$00,$00,
      $46,$00,$00,$00,
      $06,$Fc,$00,$00,
      $03,$7c,$00,$00,
      $03,$7c,$00,$00,
      $05,$bc,$00,$00,
      $05,$bc,$00,$00,
      $06,$7c,$00,$00,
      $07,$Fc,$00,$00,
      $07,$Fc,$00,$00,
      $07,$Fc,$00,$00,
      $07,$Fc,$00,$00,
      $07,$Fc,$00,$00,
      $00,$00,$00,$00,
      $00,$00,$00,$00,
      $00,$00,$00,$00,
      $00,$00,$00,$00,
      $00,$00,$00,$00,
      $00,$00,$00,$00,
      $00,$00,$00,$00);
 curdragand: array[0..curlength-1] of byte =
  (
      $3f,$ff,$ff,$ff,
      $1f,$ff,$ff,$ff,
      $0f,$ff,$ff,$ff,
      $07,$ff,$ff,$ff,
      $03,$ff,$ff,$ff,
      $01,$ff,$ff,$ff,
      $00,$ff,$ff,$ff,
      $00,$7f,$ff,$ff,
      $00,$3f,$ff,$ff,
      $00,$1f,$ff,$ff,
      $00,$0f,$ff,$ff,
      $00,$ff,$ff,$ff,
      $00,$ff,$ff,$ff,
      $10,$01,$ff,$ff,
      $30,$01,$ff,$ff,
      $70,$01,$ff,$ff,
      $f0,$01,$ff,$ff,
      $f0,$01,$ff,$ff,
      $f0,$01,$ff,$ff,
      $f0,$01,$ff,$ff,
      $f0,$01,$ff,$ff,
      $f0,$01,$ff,$ff,
      $f0,$01,$ff,$ff,
      $f0,$01,$ff,$ff,
      $f0,$01,$ff,$ff,
      $f0,$01,$ff,$ff,
      $ff,$ff,$ff,$ff,
      $ff,$ff,$ff,$ff,
      $ff,$ff,$ff,$ff,
      $ff,$ff,$ff,$ff,
      $ff,$ff,$ff,$ff,
      $ff,$ff,$ff,$ff
   );

const
 {$ifdef mswindows}
 {$ifdef usesdl3}
 sdlcursorlib = 'SDL3.dll';
 {$else}
 sdlcursorlib = 'SDL2.dll';
 {$endif}
 {$else}
 {$ifdef darwin}
 {$ifdef usesdl3}
 sdlcursorlib = 'libSDL3.dylib';
 {$else}
 sdlcursorlib = 'libSDL2.dylib';
 {$endif}
 {$else}
 {$ifdef usesdl3}
 sdlcursorlib = 'libSDL3.so';
 {$else}
 sdlcursorlib = 'libSDL2.so';
 {$endif}
 {$endif}
 {$endif}

//the first 12 system cursor ids are the same in SDL2 and SDL3:
// 0 arrow, 1 ibeam/text, 2 wait, 3 crosshair, 4 progress, 5 size nw-se,
// 6 size ne-sw, 7 size we, 8 size ns, 9 size all/move, 10 not allowed, 11 hand
function SDL_CreateSystemCursor(id: longint): SDL_Cursor; cdecl;
                                      external sdlcursorlib;

var
 sdlcursors: array[cursorshapety] of SDL_Cursor; //0 = not created yet

function gui_setcursorshape(winid: winidty; shape: cursorshapety): guierrorty;
var
 cursor: SDL_Cursor;
 id: longint;
 blank: array[0..127] of byte; //32*32 bits
begin
 if (shape = cr_default) or (shape = cr_parent) then begin
  shape:= cr_arrow;
 end;
 cursor:= sdlcursors[shape];
 if cursor = 0 then begin
  case shape of
   cr_cross: id:= 3;
   cr_wait: id:= 2;
   cr_ibeam: id:= 1;
   cr_sizever,cr_splitv: id:= 8;
   cr_sizehor,cr_splith: id:= 7;
   cr_sizebdiag,cr_bottomleftcorner,cr_toprightcorner: id:= 6;
   cr_sizefdiag,cr_topleftcorner,cr_bottomrightcorner: id:= 5;
   cr_sizeall: id:= 9;
   cr_pointinghand,cr_drag: id:= 11;
   cr_forbidden: id:= 10;
   else id:= 0;
  end;
  if shape = cr_none then begin
   fillchar(blank,sizeof(blank),0);
   cursor:= SDL_CreateCursor(pbyte(@blank),pbyte(@blank),32,32,0,0);
  end
  else begin
   cursor:= SDL_CreateSystemCursor(id);
  end;
  sdlcursors[shape]:= cursor;
  if sdldebug then begin
   writeln('CURSOR created shape=',ord(shape),' id=',id,' cursor=',cursor);
   flush(output);
  end;
 end;
 if cursor <> 0 then begin
  SDL_SetCursor(cursor);
 end;
 result:= SDL_CheckError('setcursorshape');
end;

procedure killtimer;
begin
 if timer <> 0 then begin
  SDL_RemoveTimer(timer);
  //SDL_CheckError('killtimer');
  timer:= 0;
 end;
end;

function TimerProc(interval: UInt32; param: Pointer ): UInt32;
begin
 killtimer;
 gui_postevent(tmseevent.create(ek_timer));
end;

function gui_settimer(us: longword): guierrorty;
               //send et_timer event after delay or us (micro seconds)
begin
 killtimer;
 timer:= SDL_AddTimer(us div 1000, @timerproc, nil);
 if timer = 0 then begin
  result:= gue_timer;
 end
 else begin
  result:= gue_ok;
 end;
 //result:= SDL_CheckError('settimer');
end;

procedure gui_beep;
begin
 //windows.MessageBeep($ffffffff);
end;

function gui_flushgdi(const synchronize: boolean = false): guierrorty;
begin
 //gui_hasevent; //dispachevents
 result:= gue_ok;
end;

procedure windowdestroyed(id: winidty);
begin
 delwinpos(id);
 delhintwindow(id);
 if mousewindow = id then begin
  mousewindow:= 0;
 end;
 if lastfocuswindow = id then begin
  lastfocuswindow:= 0;
 end;
 if groupleaderwindow = id then begin
  groupleaderwindow:= 0;
 end;
end;

type
 setwindowownerinfoty = record
  oldowner,newowner: winidty;
 end;
 psetwindowownerinfoty = ^setwindowownerinfoty;

type
 shapemaskty = array of byte;
 sdlshapeinfoty = record
  window: winidty;
  w,h: integer;
  mask: shapemaskty;
 end;

const
 shapewindowoptions = [wo_rounded,wo_ellipse,wo_customshape,
                       wo_transparentbackground,wo_transparentbackgroundround];
 shapevisibledark = true;  //dark pixels of mse_shapebmp are the window, like
                           //on Windows. false = light pixels.

var
 sdlshapes: array of sdlshapeinfoty;

function sdlwindowshape(const awindow: winidty; out w,h: integer): pbyte;
var
 i: integer;
begin
 result:= nil;
 w:= 0;
 h:= 0;
 for i:= 0 to high(sdlshapes) do begin
  if sdlshapes[i].window = awindow then begin
   w:= sdlshapes[i].w;
   h:= sdlshapes[i].h;
   result:= @sdlshapes[i].mask[0];
   break;
  end;
 end;
end;

procedure removesdlshape(const awindow: winidty);
var
 i: integer;
begin
 for i:= 0 to high(sdlshapes) do begin
  if sdlshapes[i].window = awindow then begin
   sdlshapes[i]:= sdlshapes[high(sdlshapes)];
   setlength(sdlshapes,high(sdlshapes));
   break;
  end;
 end;
end;

procedure fillshape(var mask: shapemaskty; const w,h: integer;
                         const r: rectty; const kind: integer);
                         //kind 0 = rectangle, 1 = rounded, 2 = ellipse
var
 x,y,x1,y1,x2,y2: integer;
 rad,dx,dy,px,py,hx,hy: double;
 inside: boolean;
begin
 x1:= r.x;
 if x1 < 0 then begin
  x1:= 0;
 end;
 y1:= r.y;
 if y1 < 0 then begin
  y1:= 0;
 end;
 x2:= r.x + r.cx;
 if x2 > w then begin
  x2:= w;
 end;
 y2:= r.y + r.cy;
 if y2 > h then begin
  y2:= h;
 end;
 rad:= mse_radiuscorner / 2;        //mse_radiuscorner = diameter of the corner
 if rad > r.cx / 2 then begin
  rad:= r.cx / 2;
 end;
 if rad > r.cy / 2 then begin
  rad:= r.cy / 2;
 end;
 for y:= y1 to y2-1 do begin
  py:= y - r.y + 0.5;
  for x:= x1 to x2-1 do begin
   px:= x - r.x + 0.5;
   inside:= true;
   case kind of
    1: begin
     dx:= 0;
     dy:= 0;
     if px < rad then begin
      dx:= rad - px;
     end
     else begin
      if px > r.cx - rad then begin
       dx:= px - (r.cx - rad);
      end;
     end;
     if py < rad then begin
      dy:= rad - py;
     end
     else begin
      if py > r.cy - rad then begin
       dy:= py - (r.cy - rad);
      end;
     end;
     if (dx > 0) and (dy > 0) then begin
      inside:= dx*dx + dy*dy <= rad*rad;
     end;
    end;
    2: begin
     hx:= r.cx / 2;
     hy:= r.cy / 2;
     dx:= (px - hx) / hx;
     dy:= (py - hy) / hy;
     inside:= dx*dx + dy*dy <= 1;
    end;
   end;
   if inside then begin
    mask[y*w + x]:= 1;
   end;
  end;
 end;
end;

procedure shapefromsurface(var shp: shapemaskty; const w,h: integer;
                      const apixmap: pixmapty; const ismask: boolean);
                      //reads the surface of the pixmap directly, like
                      //X11 which uses the mask pixmap as shape
var
 sp: CSDL_Surface;
 x,y,cx,cy: integer;
 po: plongword;
 c: longword;
 mono,vis: boolean;
begin
 if apixmap = 0 then begin
  exit;
 end;
 sp:= CSDL_Surface(ptruint(apixmap));
 if sp^.pixels = nil then begin
  exit;
 end;
 mono:= ismonopixmap(apixmap);
 cx:= sp^.w;
 if cx > w then begin
  cx:= w;
 end;
 cy:= sp^.h;
 if cy > h then begin
  cy:= h;
 end;
 for y:= 0 to cy-1 do begin
  po:= plongword(ptruint(sp^.pixels) + ptruint(y*sp^.pitch));
  for x:= 0 to cx-1 do begin
   c:= po^ and $00ffffff;
   if ismask then begin
    if mono then begin
     vis:= c <> 0;                  //set bit = opaque
    end
    else begin
     vis:= (c and $ff) >= $80;      //gray mask
    end;
   end
   else begin
    vis:= (c <= $7f7f7f) = shapevisibledark;     //like Windows
   end;
   if vis then begin
    shp[y*w + x]:= 1;
   end;
   inc(po);
  end;
 end;
end;

{$ifdef usesdl3}
function sdl3_setwindowshape(window: pointer; shape: pointer): bytebool; cdecl;
                           external 'SDL3' name 'SDL_SetWindowShape';
{$endif}

procedure addsdlshape(const awindow: winidty; const aoptions: windowoptionsty;
                                                        const w,h: integer);
var
 shp: shapemaskty;
 i,n: integer;
{$ifdef usesdl3}
 x,y: integer;
 ssurf: PSDL_Surface;
 ssp: CSDL_Surface;
 po: plongword;
 ok: bytebool;
{$endif}
begin
 if (w <= 0) or (h <= 0) then begin
  exit;
 end;
 shp:= nil;
 setlength(shp,w*h);
 fillchar(shp[0],w*h,0);
 if wo_ellipse in aoptions then begin
  fillshape(shp,w,h,makerect(0,0,w,h),2);
 end
 else begin
  if wo_transparentbackground in aoptions then begin
   if length(mse_formchild) = 0 then begin
    fillshape(shp,w,h,makerect(0,0,w,h),0);
   end
   else begin
    for i:= 0 to high(mse_formchild) do begin
     with mse_formchild[i] do begin
      fillshape(shp,w,h,makerect(left,top,width,height),0);
     end;
    end;
   end;
  end
  else begin
   if wo_customshape in aoptions then begin
    if mse_shapebmp = nil then begin
     fillshape(shp,w,h,makerect(0,0,w,h),0);
    end
    else begin
     if mse_shapebmp.masked then begin      //like X11: the mask is the shape
      shapefromsurface(shp,w,h,mse_shapebmp.mask.handle,true);
     end
     else begin                             //like Windows: dark pixels
      shapefromsurface(shp,w,h,mse_shapebmp.handle,false);
     end;
    end;
   end
   else begin
    if wo_transparentbackgroundround in aoptions then begin
     if length(mse_formchild) = 0 then begin
      fillshape(shp,w,h,makerect(0,0,w,h),1);
     end
     else begin
      for i:= 0 to high(mse_formchild) do begin
       with mse_formchild[i] do begin
        fillshape(shp,w,h,makerect(left,top,width,height),1);
       end;
      end;
     end;
    end
    else begin
     fillshape(shp,w,h,makerect(0,0,w,h),1);       //wo_rounded
    end;
   end;
  end;
 end;
 removesdlshape(awindow);
 i:= length(sdlshapes);
 setlength(sdlshapes,i+1);
 sdlshapes[i].window:= awindow;
 sdlshapes[i].w:= w;
 sdlshapes[i].h:= h;
 sdlshapes[i].mask:= shp;
 if sdldebug then begin
  n:= 0;
  for i:= 0 to w*h-1 do begin
   if shp[i] <> 0 then begin
    inc(n);
   end;
  end;
  write('SHAPEMASK visible=',n,' of ',w*h,' customshape=',
                                              wo_customshape in aoptions);
  write(' shapebmp=',mse_shapebmp <> nil);
  if mse_shapebmp <> nil then begin
   write(' masked=',mse_shapebmp.masked);
  end;
  writeln;
  flush(output);
 end;
{$ifdef usesdl3}
 //SDL 3.2 and later: the alpha channel of the shape surface sets the shape and
 //the clickable area of a window created with SDL_WINDOW_TRANSPARENT.
 //The shape surface is not freed here, SDL may keep using it.
 ssurf:= SDL_CreateRGBSurface(0,w,h,32,
                       $00FF0000,$0000FF00,$000000FF,$FF000000);
 if ssurf <> 0 then begin
  ssp:= CSDL_Surface(ptruint(ssurf));
  for y:= 0 to h-1 do begin
   po:= plongword(ptruint(ssp^.pixels) + ptruint(y*ssp^.pitch));
   for x:= 0 to w-1 do begin
    if shp[y*w + x] <> 0 then begin
     po^:= $FF000000;
    end
    else begin
     po^:= 0;
    end;
    inc(po);
   end;
  end;
  ok:= sdl3_setwindowshape(pointer(ptruint(awindow)),pointer(ptruint(ssurf)));
  if sdldebug then begin
   writeln('SETWINDOWSHAPE ok=',ok,' err=',string(SDL_GetError));
   flush(output);
  end;
 end;
{$endif}
end;


function gui_destroywindow(var awindow: windowty): guierrorty;
begin
 result:= gue_destroywindow;
 removesdlshape(awindow.id);
 SDL_DestroyWindow(awindow.id);
 result:= SDL_CheckError('destroywindow');
 windowdestroyed(awindow.id);
end;

function gui_showwindow(id: winidty): guierrorty;
begin
 if sdldebug then begin
  writeln('SHOWWINDOW before id=',ptruint(id));
  flush(output);
 end;
 sdlshowwindow(id);
{$ifdef mswindows}
 //raise the window it has just shown: a new modal message window must come
 //to the front. Not done in gui_setwindowfocus/gui_setappfocus: those are
 //called for the main window when a popup menu opens and a raise there
 //activates the main window, the menu loses the focus and closes.
 //Other platforms did not need this. Hint windows must not be raised either.
 if not ishintwindow(id) then begin
  SDL_RaiseWindow(id);
 end;
{$endif}
 if sdldebug then begin
  writeln('SHOWWINDOW after id=',ptruint(id));
  flush(output);
 end;
 result:= SDL_CheckError('showwindow');
end;

function gui_hidewindow(id: winidty): guierrorty;
begin
 SDL_HideWindow(id);
 result:= SDL_CheckError('HideWindow');
end;

function gui_raisewindow(id: winidty): guierrorty;
begin
 SDL_RaiseWindow(id);
 result:= SDL_CheckError('raisewindow');
end;

function gui_lowerwindow(id: winidty): guierrorty;
begin
 {windows.SetWindowPos(id,winidty_bottom,0,0,0,0,swp_noactivate or swp_nomove or
                          swp_noownerzorder or swp_nosize);}
 result:= gue_ok;
end;

function gui_stackunderwindow(id: winidty; predecessor: winidty): guierrorty;
begin
 predecessor:= id; //just try
 result:= gue_ok;
end;

function gui_stackoverwindow(id: winidty; predecessor: winidty): guierrorty;
begin
 predecessor:= id; //just try
 result:= gue_ok;
end;

function gui_getzorder(const ids: winidarty; out zorders: integerarty): guierrorty;
    //topevel -> highest, numbers must not be contiguous
var
 int1,foundcount: integer;
 id1: winidty;
begin
 setlength(zorders,length(ids));
 //need to fixed
 for int1:= 0 to high(ids) do begin
  zorders[int1]:= int1;
 end;
 result:= gue_ok;
 {foundcount:= 0;
 id1:= gettopwindow(0);
 while (foundcount <= high(ids)) and (id1 <> 0) do begin
  for int1:= 0 to high(ids) do begin
   if ids[int1] = id1 then begin
    zorders[int1]:= -foundcount;
    inc(foundcount);
    break;
   end;
  end;
  id1:= getnextwindow(id1,gw_winidtynext);
 end;
 if foundcount - 1 = high(ids) then begin
  result:= gue_ok
 end
 else begin
  result:= gue_windownotfound;
 end;}
end;

function gui_setwindowcaption(id: winidty; const caption: msestring): guierrorty;
begin
 result:= gue_error;
 SDL_SetWindowTitle(id,pchar(stringtolatin1(caption)));
 if (id = groupleaderwindow) and (result = gue_ok) then begin
  SDL_SetWindowTitle(applicationwindow,PChar(caption));
  result:= SDL_CheckError('setwindowcaption');
 end;
end;

function gui_setwindowtag(id: winidty; const tag: msestring): guierrorty;
begin
 result:= gue_ok;      //not used on this backend
end;

function composeicon(const icon,mask: pixmapty): PSDL_Surface;
var
 si,sm,sr: CSDL_Surface;
 res: PSDL_Surface;
 x,y,w,h: integer;
 p,pm: PLongword;
begin
 result:= 0;
 if icon = 0 then begin
  exit;
 end;
 si:= CSDL_Surface(ptruint(icon));
 res:= SDL_CreateRGBSurface(0,si^.w,si^.h,32,
                    $00FF0000,$0000FF00,$000000FF,$FF000000);
 if res = 0 then begin
  exit;
 end;
 // copy the icon into an ARGB surface, the blit converts the pixel format
 SDL_SetSurfaceBlendMode(icon,SDL_BLENDMODE_NONE);
 SDL_SetSurfaceBlendMode(res,SDL_BLENDMODE_NONE);
 SDL_UpperBlit(icon,nil,res,nil);
 sr:= CSDL_Surface(ptruint(res));
 if mask <> 0 then begin
  sm:= CSDL_Surface(ptruint(mask));
  w:= sr^.w;
  if sm^.w < w then begin
   w:= sm^.w;
  end;
  h:= sr^.h;
  if sm^.h < h then begin
   h:= sm^.h;
  end;
  for y:= 0 to h-1 do begin
   p:= PLongword(ptruint(sr^.pixels) + ptruint(y*sr^.pitch));
   pm:= PLongword(ptruint(sm^.pixels) + ptruint(y*sm^.pitch));
   for x:= 0 to w-1 do begin
    if (pm^ and $00FFFFFF) <> 0 then begin
     p^:= p^ or $FF000000;          // mask set: opaque
    end
    else begin
     p^:= p^ and $00FFFFFF;         // mask clear: transparent
    end;
    inc(p);
    inc(pm);
   end;
  end;
 end;
 result:= res;
end;

function gui_setwindowicon(id: winidty; const icon,mask: pixmapty): guierrorty;
var
 ico: PSDL_Surface;
begin
 result:= gue_error;
 if icon = 0 then begin
  result:= gue_ok;          // nothing to set, do not pass an unset surface
  exit;
 end;
 ico:= composeicon(icon,mask);
 if ico = 0 then begin
  exit;
 end;
 SDL_SetWindowIcon(id,ico);
 SDL_FreeSurface(ico);      // composeicon returns a new surface
 result:= SDL_CheckError('setwindowicon');
end;

function gui_setapplicationicon(const icon,mask: pixmapty): guierrorty;
begin
 result:= gui_setwindowicon(applicationwindow,icon,mask);
end;

type
 pidinfoty = record
  pids: procidarty;
  winid: winidty;
 end;
 ppidinfoty = ^pidinfoty;

function gui_pidtowinid(const pids: procidarty): winidty;
var
 info: pidinfoty;
begin
 info.pids:= pids;
 info.winid:= 0;
 //enumwindows(@checkproc,ptrint(@info));
 result:= info.winid;
end;

function gui_rgbtopixel(rgb: longword): pixelty;
begin
 result:= swaprgb(rgb);
end;

function gui_pixeltorgb(pixel: pixelty): longword;
begin
 result:= swaprgb(pixel);
end;

function windowvisible(handle: winidty): boolean;
begin
 result:= iswindowvisible(handle);
end;

function gui_movewindowrect(id: winidty; const dist: pointty;
                                             const rect: rectty): guierrorty;
begin
 result:= gue_scroll;      // test: let MSEgui repaint instead of scrolling pixels
end;

{
function gui_movewindowrect(id: winidty; const dist: pointty;
                                             const rect: rectty): guierrorty;
var
 asource: PSDL_Surface;
 rectsrc, rectdest: SDL_Rect;
begin
 gdi_lock;
 asource:= SDL_GetWindowSurface(id);
 if asource <> 0 then begin
  rectsrc.x:= rect.x;
  rectsrc.y:= rect.y;
  rectsrc.w:= rect.cx;
  rectsrc.h:= rect.cy;
  rectdest.x:= rect.x+dist.x;
  rectdest.y:= rect.y+dist.y;
  rectdest.w:= rect.cx;
  rectdest.h:= rect.cy;
  SDL_unlockSurface(asource);
  SDL_UpperBlit(asource,@rectsrc, asource, @rectdest);
  SDL_UpdateWindowSurface(id);
  result:= gue_ok;
 end
 else begin
  result:= gue_scroll;
 end;
 gdi_unlock;
end;

}


function getclientrect(winid: winidty; windowrect: prectty = nil): rectty;
                     //screen origin
begin
 SDL_GetWindowSize(winid,result.cx,result.cy);
 SDL_GetWindowPosition(winid,result.x,result.y);
 if waylandsdl2 then begin
  getwinpos(winid,result.x,result.y);     //SDL2 returns 0,0
 end;
 SDL_CheckError('getclientrect');
end;

function gui_getwindowrect(id: winidty; out rect: rectty): guierrorty;
var
 x,y,w,h: integer;
begin
 fillchar(rect,sizeof(rect),0);      // always return a defined rectangle
 x:= 0;
 y:= 0;
 w:= 0;
 h:= 0;
 SDL_GetWindowPosition(id,x,y);
 if waylandsdl2 then begin
  getwinpos(id,x,y);
 end;
 SDL_GetWindowSize(id,w,h);
 rect.x:= x;
 rect.y:= y;
 rect.cx:= w;
 rect.cy:= h;
 result:= SDL_CheckError('getwindowrect');
end;

function gui_getwindowpos(id: winidty; out pos: pointty): guierrorty;
var
 x,y : integer;
begin
 SDL_GetWindowPosition(id,x,y);
 if waylandsdl2 then begin
  getwinpos(id,x,y);
 end;
 pos.x:= x;
 pos.y:= y;
 result:= SDL_CheckError('getwindowpos');
end;

function gui_getrootwindow(id: winidty = 0): winidty;
begin
 result:= 0;  //SDL has no root window
end;

function gui_getpixel(const id: winidty; const pos: pointty;
                                             out pixel: pixelty): guierrorty;
begin
 pixel:= 0;
 result:= gue_error;  //SDL can not read pixels from the screen
end;

function msedisplay: pointer;
begin
 result:= nil;   //SDL has no X display
end;

function msedefaultscreenno: integer;
begin
 result:= 0;
end;

var
 configuredwindow: winidty;

procedure postconfigureevent(const id: winidty);
var
 rect1: rectty;
begin
 configuredwindow:= id;
 if gui_getwindowsize(id) <> wsi_minimized then begin
  gui_getwindowrect(id,rect1);
  if sdldebug then begin
   writeln('POSTCONFIGURE id=',ptruint(id),' rect=',rect1.x,',',rect1.y,' ',
                                                      rect1.cx,'x',rect1.cy);
   flush(output);
  end;
  if (rect1.cx > 0) and (rect1.cy > 0) then begin
   gui_postevent(twindowrectevent.create(ek_configure,id,rect1,nullpoint));
  end;
 end
 else begin
  gui_postevent(twindowevent.create(ek_hide,id));
 end;
end;

procedure sdlsetwindowpos(id: winidty; x,y: integer);
                 //SDL2 Wayland: remember the position, popups are positioned
                 //relative to their parent
var
 i,px,py: integer;
begin
 if waylandsdl2 then begin
  i:= findwinpos(id);
  if (i >= 0) and (winposs[i].parent <> 0) then begin
   px:= 0;
   py:= 0;
   getwinpos(winposs[i].parent,px,py);
   winposs[i].x:= x;
   winposs[i].y:= y;
   if sdldebug then begin
    writeln('POPUPSETPOS before id=',ptruint(id),' pos=',x,',',y,
                                        ' rel=',x-px,',',y-py);
    flush(output);
   end;
   SDL_SetWindowPosition(id,x-px,y-py);
   if sdldebug then begin
    writeln('POPUPSETPOS after id=',ptruint(id));
    flush(output);
   end;
  end
  else begin
   setwinpos(id,x,y,0);
   SDL_SetWindowPosition(id,x,y);
  end;
 end
 else begin
  SDL_SetWindowPosition(id,x,y);
 end;
end;

function gui_reposwindow(id: winidty; const rect: rectty): guierrorty;
var
 rect1: rectty;
 ww,wh: integer;
begin
 if (rect.cx <= 0) or (rect.cy <= 0) then begin
  result:= gue_ok;
  exit;
 end;
 result:= gue_resizewindow;
 rect1:= getclientrect(id);
 if not ((rect.x=rect1.x) and (rect.y=rect1.y) and
         (rect.cx=rect1.cx) and (rect.cy=rect1.cy)) then begin
  sdlsetwindowpos(id,rect.x,rect.y);
  ww:= 0;
  wh:= 0;
  SDL_GetWindowSize(id,ww,wh);
  if (ww <> rect.cx) or (wh <> rect.cy) then begin
   SDL_SetWindowSize(id,rect.cx,rect.cy);
  end;
  result:= SDL_CheckError('reposwindow');
 end
 else begin
  result:= gue_ok;
 end;
end;

function gui_getdecoratedwindowrect(id: winidty; out arect: rectty): guierrorty;
begin
 fillchar(arect,sizeof(arect),0);
 result:= gui_getwindowrect(id,arect);
end;

function gui_setdecoratedwindowrect(id: winidty; const rect: rectty;
                                    out clientrect: rectty): guierrorty;
begin
 fillchar(clientrect,sizeof(clientrect),0);
 gui_getwindowrect(id,clientrect);
 if (rect.cx > 0) and (rect.cy > 0) and
              (rect.x < 20000) and (rect.y < 20000) then begin
  sdlsetwindowpos(id,rect.x,rect.y);
 end
 else begin
 end;
 result:= SDL_CheckError('setdecoratewindowrect');
end;

function gui_setembeddedwindowrect(id: winidty; const rect: rectty): guierrorty;
begin
 result:= gue_resizewindow;
 if (rect.x < 20000) and (rect.y < 20000) then begin
  sdlsetwindowpos(id,rect.x,rect.y);
 end;
 result:= SDL_CheckError('setembeddedwindowrect');
end;

var
 mousewheelpos: integer;
 sizingwindow: winidty;
 eventlooping: integer;
 escapepressed: boolean;

{procedure gui_wakeup;
begin
 windows.postmessage(applicationwindow,wakeupmessage,0,0);
// windows.postthreadmessage(mainthread,wakeupmessage,0,0);
end;}

function gui_escapepressed: boolean;
begin
 result:= escapepressed;
end;

procedure gui_resetescapepressed;
begin
 escapepressed:= false;
end;

function gui_hasevent: boolean;
begin
 result:= SDL_HasEvents(SDL_FIRSTEVENT,SDL_LASTEVENT);
end;

var
 getevcount: integer;

var
 lastmotionwin: winidty;
 lastmotionpos: pointty;
 lastmotionbuttons: integer;

function gui_getevent_raw: tmseevent; forward;
procedure sdlwaitforevents;
         //MSEgui expects gui_getevent to block until an event arrives. Without
         //a wait the loop in gui_getevent_raw runs at full speed and uses a
         //whole cpu core. The application lock is released while sleeping,
         //like the X11 backend does around its poll().
var
 locked: boolean;
 n: integer;
begin
 if sdldebug then begin
  writeln('WAIT enter thread=',ptruint(getcurrentthreadid));
  flush(output);
 end;
 n:= 0;
 locked:= application.unlock();
 try
  while true do begin
   SDL_PumpEvents;                  //fetch the events from the system
   if gui_hasevent then begin       //also posted ones (timer, other threads)
    break;
   end;
   sleep(4);                        //at most 4 ms input latency
   inc(n);
  end;
 finally
  if locked then begin
   application.lock;
  end;
 end;
 if sdldebug then begin
  writeln('WAIT leave after ',n*4,' ms');
  flush(output);
 end;
end;

function gui_getevent_raw: tmseevent;
var
 e: SDL_Event;
 rect1: rectty;
 winid: winidty;
 key1: keyty;
 shiftstate1: shiftstatesty;
 release1: boolean;
 mousewheel1: mousewheelty;
 pt1,pt2: pointty;
 buttons: integer;
 mx, my: integer;
 btn: mousebuttonty;
 hadevents: boolean;
 textpo: pchar;
 text1: msestring;
begin
 result:= nil;
 hadevents:= gui_hasevent;      //callers like getevents only call when events
 if hadevents then begin        //are pending and must not block
  SDL_PumpEvents;
 end;
 while true do begin
  if (SDL_PollEvent(@e)>0) then begin
   case e.type_ of
    SDL_QUITEV:  begin
     application.postevent(tmseevent.create(ek_terminate));
     break;
    end;
    SDL_WINDOWEVENT : begin
     winid:= SDL_GetWindowFromID(e.window.window);
          if sdldebug then begin
      writeln('WINEVENT win=',ptruint(winid),' ev=',e.window.event);
      flush(output);
     end;
       if (e.window.event = SDL_WINDOWEVENT_ENTER) or
                     (e.window.event = SDL_WINDOWEVENT_FOCUS_GAINED) then begin
      if (winid = applicationwindow) and (lastfocuswindow <> 0) then begin
       if windowvisible(lastfocuswindow) then begin
        gui_setwindowfocus(lastfocuswindow);
       end
       else begin
        if application.activewindow <> nil then begin
         gui_setwindowfocus(application.activewindow.winid);
        end
        else begin
         if application.mainwindow <> nil then begin
          gui_setwindowfocus(application.mainwindow.winid);
         end;
        end;
       end;
      end
      else begin
       if windowvisible(winid) then begin
        lastfocuswindow:= winid;
        mousewindow:= winid;
        if e.window.event = SDL_WINDOWEVENT_FOCUS_GAINED then begin
         result:= twindowevent.create(ek_focusin,winid);
        end else if e.window.event = SDL_WINDOWEVENT_ENTER then begin
         result:= twindowevent.create(ek_enterwindow,winid)
        end;
       end;
      end;
     end else if (e.window.event = SDL_WINDOWEVENT_LEAVE) or
                     (e.window.event = SDL_WINDOWEVENT_FOCUS_LOST) then begin
      if mousewindow = winid then mousewindow:= 0;
      result:= twindowevent.create(ek_leavewindow,winid);
     end else if (e.window.event = SDL_WINDOWEVENT_CLOSE) then begin
      if winid = applicationwindow then begin
       result:= tmseevent.create(ek_terminate);
      end else begin
       result:= twindowevent.create(ek_close,winid);
      end;
              end else if (e.window.event = SDL_WINDOWEVENT_RESIZED)
      or (e.window.event = SDL_WINDOWEVENT_SIZE_CHANGED) then begin
      postconfigureevent(winid);
      // after a size change the whole window must be repainted
      gui_getwindowrect(winid,rect1);
      rect1.x:= 0;      // expose rectangles are in window coordinates
      rect1.y:= 0;
      application.postevent(twindowrectevent.create(ek_expose,winid,rect1,nullpoint));
      SDL_CheckError('resized');
     end else if (e.window.event = SDL_WINDOWEVENT_EXPOSED) then begin
      gui_getwindowrect(winid,rect1);
      rect1.x:= 0;      // expose rectangles are in window coordinates
      rect1.y:= 0;
      result:= twindowrectevent.create(ek_expose,winid,rect1,nullpoint);
          end else if (e.window.event = SDL_WINDOWEVENT_MOVED) then begin
      postconfigureevent(winid);
     end else if (e.window.event = SDL_WINDOWEVENT_HIDDEN) then begin  result:= twindowevent.create(ek_hide,winid);
     end else if (e.window.event = SDL_WINDOWEVENT_SHOWN) then begin
      result:= twindowevent.create(ek_show,winid);
     end;
     if winid = sizingwindow then begin
      inc(eventlooping);
      try
       tapplication1(application).eventloop(true);
      finally
       dec(eventlooping);
      end;
     end;
     break;
    end;
    SDL_TEXTINPUT: begin
     //only the text of this event: no accumulation, otherwise key repeat
     //or overlapping keys send old characters again
     textpo:= pchar(e.text.text);
     text1:= utf8tostring(textpo,length(textpo));  // UTF-8 -> UTF-16
     if sdldebug then begin
      write('TEXTINPUT n=',length(text1));
      if length(text1) > 0 then begin
       write(' c1=',ord(text1[1]));
      end;
      writeln;
      flush(output);
     end;
     if text1 <> '' then begin
      result:= tkeyevent.create(SDL_GetWindowFromID(e.text.window),false,
                  key_none,key_none,shiftstate,text1,e.text.timestamp*1000);
      break;
     end;
    end;
    SDL_KEYDOWN : begin
     key1:= SDL_KeyCodeToKey(e.key.keysym.sym);
     shiftstate:= SDL_GetShiftState(e.key);
     if key1 = key_escape then begin
      escapepressed:= true;
     end;
     if sdldebug then begin
      writeln('KEYDOWN key=',ord(key1));
      flush(output);
     end;
     //the characters come with SDL_TEXTINPUT, not with the key event
     result:= tkeyevent.create(SDL_GetWindowFromID(e.key.window),false,
       key1,key1,shiftstate,'',e.key.timestamp*1000);
     break;
    end;
    SDL_KEYUP : begin
     key1:= SDL_KeyCodeToKey(e.key.keysym.sym);
     shiftstate:= SDL_GetShiftState(e.key);
     if sdldebug then begin
      writeln('KEYUP key=',ord(key1));
      flush(output);
     end;
     result:= tkeyevent.create(SDL_GetWindowFromID(e.key.window),true,
       key1,key1,shiftstate,'',e.key.timestamp*1000);
     break;
    end;
    SDL_MOUSEBUTTONDOWN: begin
     lastmotionwin:= 0;               //a button change ends the duplicate check
     // real button mask from SDL, the e.button record has wrong fields
     buttons:= SDL_GetMouseState(@mx, @my);
     if (buttons and 1) <> 0 then begin
      lastbutton:= 1;
      btn:= mb_left;
     end
     else if (buttons and 2) <> 0 then begin
      lastbutton:= 2;
      btn:= mb_middle;
     end
     else if (buttons and 4) <> 0 then begin
      lastbutton:= 3;
      btn:= mb_right;
     end
     else begin
      lastbutton:= 1;
      btn:= mb_left;
     end;
     shiftstate1:= sdlmousetoshiftstate(buttons);
     shiftstate1:= shiftstate1+shiftstate;
     release1:= false;

     winid:= SDL_GetWindowFromID(e.button.window);
     mousewindow:= winid;

     pt1.x:= mx;
     pt1.y:= my;
{$ifdef mswindows}
     // SDL_GetMouseState is relative to the SDL mouse focus window, which can
     // differ from the window of the event (popup menus, after a mouse
     // capture). Use the screen position instead.
     if winid <> 0 then begin
      pt2:= gui_getpointerpos;
      subpoint1(pt2,getclientrect(winid).pos);
      if (pt2.x <> pt1.x) or (pt2.y <> pt1.y) then begin
       if sdldebug then begin
        writeln('MOUSEPOS fix win=',ptruint(winid),' state=',pt1.x,',',pt1.y,
                                        ' screen=',pt2.x,',',pt2.y);
       end;
       pt1:= pt2;
      end;
     end;
{$endif}

     if sdldebug then begin
      writeln('BUTTONDOWN win=',ptruint(winid),' pos=',pt1.x,',',pt1.y,
              ' btn=',ord(btn),' shiftstate=$',
              inttohex(longword(shiftstate1),8),' keyshift=$',
              inttohex(longword(shiftstate),8));
      flush(output);
     end;
       result:= tmouseevent.create(winid,release1,
      btn,mw_none,
      pt1,shiftstate1, e.button.timestamp*1000);
      //writeln('DOWN ',pt1.x,',',pt1.y,' btn=',ord(btn));
     break;
    end;
          SDL_MOUSEMOTION: begin
     buttons:= SDL_GetMouseState(@mx, @my);
     shiftstate1:= sdlmousetoshiftstate(buttons);
     shiftstate1:= shiftstate1+shiftstate;
     if (buttons and 1) <> 0 then begin
      shiftstate1:= shiftstate1 + [ss_left];
     end;
     if (buttons and 2) <> 0 then begin
      shiftstate1:= shiftstate1 + [ss_middle];
     end;
     if (buttons and 4) <> 0 then begin
      shiftstate1:= shiftstate1 + [ss_right];
     end;
     release1:= false;

     winid:= SDL_GetWindowFromID(e.motion.window);
     mousewindow:= winid;

     pt1.x:= mx;
     pt1.y:= my;
{$ifdef mswindows}
     // SDL_GetMouseState is relative to the SDL mouse focus window, which can
     // differ from the window of the event (popup menus, after a mouse
     // capture). Use the screen position instead.
     if winid <> 0 then begin
      pt2:= gui_getpointerpos;
      subpoint1(pt2,getclientrect(winid).pos);
      if (pt2.x <> pt1.x) or (pt2.y <> pt1.y) then begin
       if sdldebug then begin
        writeln('MOUSEPOS fix win=',ptruint(winid),' state=',pt1.x,',',pt1.y,
                                        ' screen=',pt2.x,',',pt2.y);
       end;
       pt1:= pt2;
      end;
     end;
{$endif}

     if (winid = lastmotionwin) and (pt1.x = lastmotionpos.x) and
        (pt1.y = lastmotionpos.y) and (buttons = lastmotionbuttons) then begin
      //Same window, position and buttons as the last motion event: a
      //synthetic WM_MOUSEMOVE from the system (a repaint or window change
      //under a stationary pointer). Passing it on makes a popup menu update
      //its item state, repaint, and so provoke the next one (endless flash).
      if sdldebug then begin
       writeln('MOTION duplicate skipped win=',ptruint(winid),' pos=',
                                                       pt1.x,',',pt1.y);
       flush(output);
      end;
     end
     else begin
      lastmotionwin:= winid;
      lastmotionpos:= pt1;
      lastmotionbuttons:= buttons;
      result:= tmouseevent.create(winid,release1,
       mb_none,mw_none,
       pt1,shiftstate1, e.motion.timestamp*1000);

      if sdldebug then begin
       writeln('MOTION win=',ptruint(winid),' pos=',pt1.x,',',pt1.y,
               ' buttons=',buttons,' shiftstate=$',
               inttohex(longword(shiftstate1),8));
       flush(output);
      end;
      break;
     end;
    end;
    SDL_MOUSEBUTTONUP: begin
     lastmotionwin:= 0;               //a button change ends the duplicate check
     // the mask is already 0 on release: use the button remembered on press
     buttons:= SDL_GetMouseState(@mx, @my);
     shiftstate1:= sdlmousetoshiftstate(buttons);
     shiftstate1:= shiftstate1+shiftstate;
     release1:= true;

     winid:= SDL_GetWindowFromID(e.button.window);

     if (mx = 0) and (my = 0) then begin
      pt1:= gui_getpointerpos;
      subpoint1(pt1, getclientrect(winid).pos);
     end
     else begin
      pt1.x:= mx;
      pt1.y:= my;
     end;

     case lastbutton of
      2: btn:= mb_middle;
      3: btn:= mb_right;
      else btn:= mb_left;
     end;

    if sdldebug then begin
     writeln('BUTTONUP win=',ptruint(winid),' pos=',pt1.x,',',pt1.y,
             ' btn=',ord(btn),' shiftstate=$',inttohex(longword(shiftstate1),8));
     flush(output);
    end;
    result:= tmouseevent.create(winid,release1,
      btn,mw_none,
      pt1,shiftstate1, e.button.timestamp*1000);
    //  writeln('UP ',pt1.x,',',pt1.y,' btn=',ord(btn));
     break;
    end;
    SDL_MOUSEWHEEL: begin
     if mousewindow <> 0 then begin
      pt1:= gui_getpointerpos;
      subpoint1(pt1,getclientrect(mousewindow).pos);
      winid:= SDL_GetWindowFromID(e.wheel.window);
      buttons:= e.wheel.y;               // notches, positive = away from user
      if e.wheel.direction = 1 then begin
       buttons:= -buttons;               // SDL_MOUSEWHEEL_FLIPPED
      end;
      if sdldebug then begin
       writeln('WHEEL y=',e.wheel.y,' direction=',e.wheel.direction,
               ' notches=',buttons);
       flush(output);
      end;
      if buttons <> 0 then begin
       if buttons > 0 then begin
        mousewheel1:= mw_up;
       end
       else begin
        mousewheel1:= mw_down;
        buttons:= -buttons;
       end;
       while buttons > 1 do begin
        application.postevent(tmouseevent.create(winid,false,
              mb_none,mousewheel1,pt1,shiftstate,e.wheel.timestamp*1000));
        dec(buttons);
       end;
       result:= tmouseevent.create(winid,false,
              mb_none,mousewheel1,pt1,shiftstate,e.wheel.timestamp*1000);
      end;
     end;
     break;
    end;
    SDL_USEREVENT: begin
     result:= tmseevent(e.user.data1);
     break;
    end;
   end;
  end
  else begin
   if hadevents then begin
    break;                //pending events were all internal, return nil
   end;
   sdlwaitforevents;      //nothing pending: sleep instead of spinning
  end;
 end;
end;

function gui_getevent: tmseevent;
begin
 result:= gui_getevent_raw;
 if sdldebug and (getevcount < 80) then begin
  inc(getevcount);
  if result <> nil then begin
   writeln('GETEVENT ',result.classname,' kind=',ord(result.kind));
  end
  else begin
   writeln('GETEVENT nil');
  end;
  flush(output);
 end;
end;

function gui_postevent(event: tmseevent): guierrorty;
var
 sdlevent: SDL_Event;
 r: integer;
 cn: string;
 kind1: integer;
begin
 result:= gue_postevent;
 cn:= '';
 kind1:= 0;
 if sdldebug then begin
  cn:= event.classname;        //read before the push, the event may be freed
  kind1:= ord(event.kind);
 end;
 fillchar(sdlevent,sizeof(sdlevent),0);
 sdlevent.type_:= SDL_USEREVENT;
 sdlevent.user.data1:= pointer(event);
 r:= SDL_PushEvent(@sdlevent);
 if r > 0 then begin
  result:= gue_ok;
 end;
 if sdldebug then begin
  writeln('POSTEVENT ',cn,' kind=',kind1,' thread=',
                         ptruint(getcurrentthreadid),' r=',r);
  flush(output);
 end;
end;

function createapphandle(out id: winidty): guierrorty;
var
 str1: string;
begin
 str1:= application.applicationname;
 {$ifdef usesdl3}
 //$00000008 = SDL_WINDOW_HIDDEN, the application window must never be visible
 id:= SDL_CreateWindow(pchar(str1),0,0,0,0,$00000008);
 {$else}
 //SDL2: original call (the value is really SDL_WINDOW_OPENGL), test only
 id:= SDL_CreateWindow(pchar(str1),0,0,0,0,SDL_WINDOWEVENT_HIDDEN);
 {$endif}
 if id = 0 then begin
  result:= gue_createwindow;
  SDL_CheckError('createapphandle');
 end
 else begin
  result:= gue_ok;
 end;
end;

function gui_settransientfor(var awindow: windowty; const transientfor: winidty): guierrorty;
begin
{ with awindow,win32windowty(platformdata).d do begin
  if not istaskbar then begin
   setwindowlong(id,gwl_winidtyparent,transientfor); //no taskbar widget if called!
// transientfor can be destroyed
  end;
 end;}
 result:= gue_ok;
end;

function gui_windowatpos(const pos: pointty): winidty;
              //pos = screen coordinates, result = 0 if no window of the
              //application is there. SDL has no "window at point" function:
              //the application windows are tested, newest first
var
 i: integer;
 id1: winidty;
 rect1: rectty;
begin
 result:= 0;
 for i:= application.windowcount - 1 downto 0 do begin
  id1:= application.windows[i].winid;
  if (id1 <> 0) and windowvisible(id1) and
                           (gui_getwindowsize(id1) <> wsi_minimized) then begin
   gui_getwindowrect(id1,rect1);
   if pointinrect(pos,rect1) then begin
    result:= id1;
    break;
   end;
  end;
 end;
 if sdldebug then begin
  writeln('WINDOWATPOS pos=',pos.x,',',pos.y,' result=',ptruint(result));
  flush(output);
 end;
end;

function gui_setsizeconstraints(id: winidty; const min,max: sizety): guierrorty;
begin
 result:= gue_ok; //nothing to do on win32
end;

function gui_setwindowgroup(id: winidty; group: winidty): guierrorty;
begin
 result:= gue_ok;
end;

const
 waylandpopups = false;   // true: real Wayland popups, currently hides the main window


function gui_createwindow(const rect: rectty;
                             var options: internalwindowoptionsty;
                             var awindow: windowty): guierrorty;
var
 windowstyleex: SDL_WindowFlags;
 popupflags: SDL_WindowFlags;
 rect1: rectty;
 classname: pchar;
 ownerwindow: winidty;
 drv: string;
 parentwin: winidty;
 realpopup: boolean;
 px,py: integer;
begin
 px:= 0;
 py:= 0;
 fillchar(awindow,sizeof(awindow),0);
 with awindow,options do begin
  ownerwindow:= applicationwindow;
{$ifdef usesdl3}
  windowstyleex:= $00000008;     //hidden, the SDL3 shim shows it when ready
{$else}
  windowstyleex:= SDL_WINDOW_HIDDEN;  //shown by gui_showwindow
{$endif}
   if options * noframewindowtypes <> [] then begin
   windowstyleex:= windowstyleex or SDL_WINDOW_BORDERLESS;
  end else begin
   windowstyleex:= windowstyleex or SDL_WINDOW_RESIZABLE;
  end;
{$ifdef usesdl3}
  if options * shapewindowoptions <> [] then begin
   windowstyleex:= windowstyleex or $40000000;   //SDL_WINDOW_TRANSPARENT
  end;
  //HiDPI: SDL_WINDOW_HIGH_PIXEL_DENSITY, MSESDLSCALE=1 switches it off
  if getenvironmentvariable('MSESDLSCALE') <> '1' then begin
   windowstyleex:= windowstyleex or $00002000;
  end;
{$endif}
{$ifdef usesdl2}
  //HiDPI (only effective on native Wayland), MSESDLSCALE=1 switches it off
  if getenvironmentvariable('MSESDLSCALE') <> '1' then begin
   windowstyleex:= windowstyleex or $00002000;   //SDL_WINDOW_ALLOW_HIGHDPI
  end;
{$endif}
  if pos = wp_minimized then begin
   windowstyleex:= windowstyleex or SDL_WINDOW_MINIMIZED;
  end else if pos = wp_maximized then begin
   windowstyleex:= windowstyleex or SDL_WINDOW_MAXIMIZED;
  end else if (pos = wp_fullscreen) or (pos = wp_fullscreenvirt) then begin
   windowstyleex:= windowstyleex or SDL_WINDOW_FULLSCREEN;
  end;
  if wo_taskbar in options then begin
   SDL_HideWindow(applicationwindow);
   ownerwindow:= 0;
  end;
  result:= gue_createwindow;
  rect1:= rect;
  classname:= widgetclassname;

  if not ((transientfor <> 0) or
                 (options * [wo_popup,wo_message,wo_notaskbar] <> [])) then begin
   if parent <> 0 then begin
    classname:= childwidgetclassname;
   end else begin
    classname:= widgetclassname;
   end;
  end;

  drv:= string(SDL_GetCurrentVideoDriver);
  popupflags:= 0;
  realpopup:= false;
  id:= 0;

{$ifdef usesdl3}
  if (wo_popup in options) and (drv = 'wayland') then begin
   // native Wayland: a real popup window, placed by the compositor relative
   // to its parent window
   parentwin:= transientfor;
   if parentwin = 0 then begin
    parentwin:= lastfocuswindow;
   end;
   if parentwin <> 0 then begin
    if wo_tooltip in options then begin
     //hint: tooltip type, no input grab, no focus
     id:= SDL_CreatePopupWindow(parentwin,rect1.x,rect1.y,rect1.cx,rect1.cy,
                                              windowstyleex or $00040000);
    end
    else begin
     //menu: popup type with grab
     id:= SDL_CreatePopupWindow(parentwin,rect1.x,rect1.y,rect1.cx,rect1.cy,
                                              windowstyleex or $00080000);
    end;
    realpopup:= id <> 0;
   end;
   if sdldebug then begin
    writeln('POPUP parent=',ptruint(parentwin),' id=',ptruint(id),
            ' tooltip=',wo_tooltip in options);
    flush(output);
   end;
  end;
{$endif}

{$ifdef usesdl2}
  if (wo_popup in options) and waylandsdl2 and (sdl2popupmode > 0) and
       ((sdl2popupmode >= 2) or not (wo_tooltip in options)) then begin
   // native Wayland: menus and hints are real popup windows, the position
   // is relative to the parent window (keyboard focus / mouse focus window)
   if wo_tooltip in options then begin
    parentwin:= SDL_GetMouseFocus;
   end
   else begin
    parentwin:= SDL_GetKeyboardFocus;
   end;
   if parentwin = 0 then begin
    parentwin:= SDL_GetKeyboardFocus;
   end;
   if parentwin <> 0 then begin
    px:= 0;
    py:= 0;
    getwinpos(parentwin,px,py);
    if wo_tooltip in options then begin
     id:= SDL_CreateWindow(classname,rect1.x-px,rect1.y-py,rect1.cx,rect1.cy,
                                              windowstyleex or $00040000);
    end
    else begin
     id:= SDL_CreateWindow(classname,rect1.x-px,rect1.y-py,rect1.cx,rect1.cy,
                                              windowstyleex or $00080000);
    end;
    realpopup:= id <> 0;
    if realpopup then begin
     setwinpos(id,rect1.x,rect1.y,parentwin);
    end
    else begin
     SDL_ClearError;
    end;
   end;
   if sdldebug then begin
    writeln('POPUP2 parent=',ptruint(parentwin),' parentpos=',px,',',py,
            ' id=',ptruint(id),' tooltip=',wo_tooltip in options,
            ' pos=',rect1.x,',',rect1.y);
    flush(output);
   end;
  end;
{$endif}

  if id = 0 then begin
   // small hint windows must not take the focus: X11, and Windows where the
   // hint was activated, the main window lost the focus (FOCUS_LOST ->
   // leave window) and MSEgui closed the hint again at once (a flash)
   if ((wo_popup in options) and (drv = 'x11') and
                         (rect1.cx <= 100) and (rect1.cy <= 100)) or
      ((wo_popup in options) and (drv = 'windows')) then begin
{$ifdef usesdl3}
    // SDL3: the shim strips SDL_WINDOW_TOOLTIP, so ask for a window that
    // never takes the focus: NOT_FOCUSABLE $80000000 + ALWAYS_ON_TOP $00010000
    windowstyleex:= windowstyleex or $80000000 or $00010000;
{$else}
    popupflags:= $00040000;         // SDL_WINDOW_TOOLTIP
    windowstyleex:= windowstyleex or popupflags;
{$endif}
   end;
   if sdldebug then begin
    writeln('BEFORE CreateWindow popup=',wo_popup in options,
            ' flags=',inttohex(windowstyleex,8),
            ' size=',rect1.cx,'x',rect1.cy);
    flush(output);
   end;
   if (pos=wp_screencentered) then begin
    id:= SDL_CreateWindow(classname,SDL_WINDOWPOS_CENTERED,
                     SDL_WINDOWPOS_CENTERED,rect1.cx,rect1.cy,windowstyleex);
   end
   else begin
    id:= SDL_CreateWindow(classname,rect1.x,rect1.y,rect1.cx,rect1.cy,
                                                              windowstyleex);
   end;
  end;

  // Drop the temporary utility window created by createapphandle
  // to clean up the duplicate taskbar icon
  if (applicationwindow <> 0) and (applicationwindow <> id) then begin
   SDL_DestroyWindow(applicationwindow);
   applicationwindow:= 0;
  end;

  result:= SDL_CheckError('createwindow');
  if (id <> 0) and (wo_popup in options) then begin
   addhintwindow(id);
  end;
  if waylandsdl2 and (id <> 0) and not realpopup then begin
   setwinpos(id,rect1.x,rect1.y,0);       //SDL2 can not tell the position
  end;

  if (id <> 0) and (options * shapewindowoptions <> []) then begin
   addsdlshape(id,options,rect1.cx,rect1.cy);   //alpha mask, see gdi_endpaint
   if sdldebug then begin
    writeln('SHAPE window=',ptruint(id),' size=',rect1.cx,'x',rect1.cy);
    flush(output);
   end;
  end;

  if (transientfor <> 0) or
                 (options * [wo_popup,wo_message,wo_notaskbar] <> []) then begin
   if transientfor <> 0 then begin
    ownerwindow:= transientfor;
   end;
   if (transientfor = 0) and (parent = 0) and not realpopup and
                                                   not waylandsdl2 then begin
    SDL_SetWindowPosition(id,0,0);
   end;
  end
  else begin
   if setgroup and (groupleader = 0) or (wo_groupleader in options) then begin
    groupleaderwindow:= id;
   end;
  end;
  if (icon <> 0) and (parent = 0) then begin
   gui_setwindowicon(id,icon,iconmask);
   if (groupleaderwindow = id) then begin
    gui_setwindowicon(applicationwindow,icon,iconmask);
   end;
  end;
{$ifdef usesdl2}
  if (id <> 0) and (result = gue_ok) then begin
   //SDL2 sends no size event for a window created hidden (Wayland: not
   //until it is mapped). MSEgui waits for the first configure event in
   //checkwindow, so post it here.
   postconfigureevent(id);
  end;
{$endif}
 end;
end;


function gui_getparentwindow(const awindow: winidty): winidty;
begin
 result:= awindow;
// result:= getparent(awindow);
 //result:= getancestor(awindow,ga_parent);
end;

function gui_reparentwindow(const child: winidty; const parent: winidty;
                            const pos: pointty): guierrorty;
var
 rect1: rectty;
begin
 result:= gue_reparent;
 {if setparent(child,parent) <> 0 then begin
  if parent = 0 then begin
   result:= gui_getwindowrect(child,rect1);
   if result = gue_ok then begin
    rect1.pos:= pos;
    result:= gui_reposwindow(child,rect1);
   end;
  end
  else begin
   if setwindowpos(child,0,pos.x,pos.y,0,0,swp_nosize or swp_nozorder or
                               swp_noownerzorder or swp_noactivate) then begin
    result:= gue_ok;
   end;
  end;
 end;}
end;

type
 enumchildinfoty = record
  childlist: winidarty;
  count: integer;
  parent: winidty;
 end;
 penumchildinfoty = ^enumchildinfoty;

{function getchildren(child: winidty; data: lparam): winbool; stdcall;
begin
 with penumchildinfoty(data)^ do begin
  if gui_getparentwindow(child) = parent then begin
   additem(childlist,child,count);
  end;
 end;
 result:= true;
end;}

function gui_getchildren(const id: winidty; out children: winidarty): guierrorty;
var
 info: enumchildinfoty;
begin
 fillchar(info,sizeof(info),0);
 {with info do begin
  parent:= id;
  enumchildwindows(id,@getchildren,ptruint(@info));
  setlength(childlist,count);
  children:= childlist;
 end;}
 result:= gue_ok;
end;

function gui_setmainthread: guierrorty; //set mainthread to currentthread
begin
 mainthread:= getcurrentthreadid;
 result:= gue_ok;
end;

function gui_getscreenrect(const id: winidty): rectty; //0 -> virtual screen
var
 arect: SDL_Rect;
begin
 fillchar(arect,sizeof(arect),0);
 SDL_GetDisplayBounds(0,@arect);
 if (arect.w <= 0) or (arect.h <= 0) then begin
  arect.x:= 0;
  arect.y:= 0;
  arect.w:= 1024;          // fallback: MSEgui must never see an empty screen
  arect.h:= 768;
 end;
 result.x:= arect.x;
 result.y:= arect.y;
 result.cx:= arect.w;
 result.cy:= arect.h;
 SDL_CheckError('getscreenrect');
end;

function gui_getworkarea(id: winidty): rectty;
var
 rect1: SDL_Rect;
begin
 fillchar(rect1,sizeof(rect1),0);
 SDL_GetDisplayBounds(0,@rect1);
 if (rect1.w <= 0) or (rect1.h <= 0) then begin
  rect1.x:= 0;
  rect1.y:= 0;
  rect1.w:= 1024;
  rect1.h:= 768;
 end;
 result.x:= rect1.x;
 result.y:= rect1.y;
 result.cx:= rect1.w;
 result.cy:= rect1.h;
end;


{function traycommand(var child: windowty;
                       const command: integer; const flags: integer = 0;
                             const CallbackMessage: UINT = 0;
                             const Icon: HICON = 0;
                             const Tip: msestring = '';
                             const State: DWORD = 0;
                             const StateMask: DWORD = 0;
                             const Info: msestring = '';
                             const Timeout: UINT = 0;
                             const Version: UINT = 0;
                             const InfoTitle: msestring = '';
                             const InfoFlags: DWORD = 0): guierrorty;

// traycommand(child,command,flags,0,0,'',0,0,'',0,0,'',0);

 procedure movestr(const source: msestring; var dest; const acount: integer);
 var
  int1: integer;
 begin
  int1:= length(source);
  if int1 > acount then begin
   int1:= acount;
  end;
  move(source[1],dest,int1*sizeof(widechar));
 end;

var
// dataa: notifyicondataa;
// dataw: notifyicondataw_2;
// int1: integer;
begin
 result:= checkshellinterface;
 if result = gue_ok then begin
  result:= gue_notraywindow;
  if iswin95 then begin
  end
  else begin
   fillchar(dataw,sizeof(dataw),0);
   with dataw do begin
    cbsize:= sizeof(dataw);
    wnd:= child.id;
    uflags:= flags;
    uCallbackMessage:= CallbackMessage;
    hIcon:= Icon;
    movestr(tip,szTip,sizeof(szTip));
    dwState:= State;
    dwStateMask:= StateMask;
    movestr(Info,szInfo,256);
    if command = nim_setversion then begin
     u.uVersion:= version;
    end
    else begin
     u.uTimeout:= Timeout;
    end;
    movestr(InfoTitle,szInfoTitle,64);
    dwInfoFlags:= InfoFlags;
   end;
   if shell_notifyiconw(command,@dataw) then begin
    result:= gue_ok;
   end;
  end;
 end;
end;
}
function docktotray(var child: windowty): guierrorty;
begin
{ result:= traycommand(child,nim_add,nif_message,traycallbackmessage);
 if result = gue_ok then begin
  result:= traycommand(child,nim_setversion,0,0,0,'',0,0,'',0,0);
 end;}
end;

function undockfromtray(var child: windowty): guierrorty;
begin
 //result:= traycommand(child,nim_delete);
end;

function gui_showsysdock(var awindow: windowty): guierrorty;
begin
 result:= gui_hidewindow(awindow.id);
end;

function gui_hidesysdock(var awindow: windowty): guierrorty;
begin
 result:= gui_hidewindow(awindow.id);
end;

function gui_docktosyswindow(var child: windowty;
                                   const akind: syswindowty): guierrorty;
var
 rect1: rectty;
 pt1: pointty;
begin
{ gui_hidewindow(child.id);
 if akind = sywi_none then begin
  result:= undockfromtray(child);
  getwindowrectpa(child.id,rect1,pt1);
  result:= gui_reparentwindow(child.id,0,subpoint(rect1.pos,pt1));
 end
 else begin
  result:= gue_windownotfound;
  case akind of
   sywi_tray: begin
    result:= docktotray(child);
   end;
  end;
 end;}
end;

function gui_undockfromsyswindow(var child: windowty): guierrorty;
                    //hides window
begin
 gui_hidewindow(child.id);
 result:= undockfromtray(child);
end;

function gui_traymessage(var awindow: windowty; const message: msestring;
                          out messageid: longword;
                          const timeoutms: longword = 0): guierrorty;
var
 int1: integer;
begin
 messageid:= 1;
 int1:= timeoutms;
 if timeoutms = 0 then begin
  int1:= bigint;
 end;
 //result:= traycommand(awindow,nim_modify,nif_info,0,0,'',0,0,
 //         message,int1,0,'',0);
end;

function gui_canceltraymessage(var awindow: windowty;
                          const messageid: longword): guierrorty;
begin
 result:= gue_notraywindow;
end;


function gui_settrayicon(var awindow: windowty;
                                     const icon,mask: pixmapty): guierrorty;
begin
 result:= gue_notraywindow;   // tray icons are not implemented in the SDL backend
end;

function gui_settrayhint(var awindow: windowty;
                                     const hint: msestring): guierrorty;
begin
 result:= gue_notraywindow;
end;

function gui_initcolormap: guierrorty;
begin
 result:= gue_ok; //dummy
end;

function gui_init: guierrorty;
begin
  // Wayland/Mesa libraries expect masked FPU exceptions
 SetExceptionMask([exInvalidOp, exDenormalized, exZeroDivide, exOverflow, exUnderflow, exPrecision]);
 // Tells SDL2 your ideal preference hierarchy depending on which OS it runs on
 SDL_SetHint('SDL_VIDEODRIVER', 'wayland,cocoa,windows,x11');
 //Windows: SDL_RaiseWindow works also if the application is not the
 //foreground one, needed for modal message windows
 SDL_SetHint('SDL_FORCE_RAISEWINDOW', '1');
 //Windows: the click that gives an inactive window the focus is swallowed by
 //SDL by default. MSEgui has several windows (palette, designer forms,
 //menus) and the first click on another window must reach the widget, for
 //example the click on a form after a palette button was selected.
 SDL_SetHint('SDL_MOUSE_FOCUS_CLICKTHROUGH', '1');
 {$if defined(usesdl3) and defined(mswindows)}
 //SDL3 on Windows is DPI aware and works in device pixels (pixel density 1),
 //so the UI would be tiny on a scaled display. Like SDL2: let Windows scale
 //the window. A value set by the user in the environment variable
 //SDL_WINDOWS_DPI_AWARENESS (for example permonitorv2) is kept.
 if getenvironmentvariable('SDL_WINDOWS_DPI_AWARENESS') = '' then begin
  SDL_SetHint('SDL_WINDOWS_DPI_AWARENESS', 'unaware');
 end;
 {$endif}
 SDL_Init(SDL_INIT_EVERYTHING);
 SDL_CheckError('Init video');
 {$ifdef usesdl3}
 if string(SDL_GetCurrentVideoDriver) = 'x11' then begin
  //without this SDL3 builds a hidden OpenGL renderer at the first
  //SDL_GetWindowSurface and recreates the window = visible flash
  SDL_SetHint('SDL_FRAMEBUFFER_ACCELERATION','0');
 end;
 {$endif}
 waylandmode:= string(SDL_GetCurrentVideoDriver) = 'wayland';
 waylandsdl2:= false;
 sdl2popupmode:= 0;
 {$ifdef usesdl2}
 waylandsdl2:= waylandmode;
 //SDL2 Wayland popups can hang in SDL_ShowWindow, off unless asked for
 sdl2popupmode:= strtointdef(getenvironmentvariable('MSESDL2POPUP'),0);
 {$endif}
 if sdldebug then begin
  writeln('GUI_INIT driver=',string(SDL_GetCurrentVideoDriver));
  flush(output);
 end;
 mousewindow:= 0;
 mousecursor:= 0;
 applicationwindow:= 0;
 fillchar(keystate,sizeof(keystate),0);
 shiftstate:= [];
 charbuffer:= '';
 gui_setmainthread;
 //desktopwindow:= getdesktopwindow;

 if applicationallocated then begin
  createapphandle(applicationwindow);
 end;
 result:= gue_ok;
end;

function gui_deinit: guierrorty;
var
 acursor: cursorshapety;

begin
 killtimer;
 //killmouseidletimer;
 if applicationwindow <> 0 then begin
  SDL_DestroyWindow(applicationwindow);
  SDL_CheckError('deinit');
  applicationwindow:= 0;
 end;
 //unregisterclass(widgetclassname,hinstance);
 //widgetclass:= 0;

 SDL_Quit;
 //msegdi32gdi.deinit;

 result:= gue_ok;
 mainthread:= 0;
 mousewindow:= 0;
 mousecursor:= 0;
 for acursor:= low(acursor) to high(acursor) do begin
  if cursors[acursor] <> 0 then begin
   //destroycursor(cursors[acursor]);
   cursors[acursor]:= 0;
  end;
 end;
end;

function gui_getgdifuncs: pgdifunctionaty;
begin
 result:= sdlgetgdifuncs;
end;

procedure GUI_DEBUGBEGIN;
begin
// setactivewindow(0);
end;

procedure GUI_DEBUGEND;
begin
end;

function gui_registergdi: guierrorty;
begin
 registergdi(sdlgetgdifuncs);
 result:= gue_ok;
end;

initialization
end.
