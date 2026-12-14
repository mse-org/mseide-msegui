{ MSEgui Copyright (c) 2026 by Martin Schreiber

    See the file COPYING.MSE, included in this distribution,
    for details about the copyright.

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
}
{ MSAA (IAccessible) bridge for Windows: publishes the MSEgui widgets so
  that screen readers like Narrator and NVDA can read them.

  Step 1: the window client area answers WM_GETOBJECT with an IAccessible
  object, the widgets are child objects. Name, value, description, role,
  state, location, focus, hit test, navigation, default action, events for
  focus and check box state.
  Not yet: menu items, tab pages, grid cells, slider and progress bar
  values, text caret and selection.

  The unit starts itself unless the environment variable MSEMSAA is 0.
  MSEMSAADEBUG=1 writes the requests to stderr. }
unit msemsaa;
{$ifdef FPC}{$mode objfpc}{$h+}{$interfaces corba}{$endif}
{$R-}{$Q-}
interface
uses
 msetypes,msestrings;

function msaaenable(): boolean;     //true if ok
procedure msaadisable();
function msaaenabled(): boolean;
function msaalasterror(): string;

var
 msaadebug: boolean = false;      //writeln of requests

implementation
uses
 windows,activex,classes,mclasses,sysutils,mseguiintf,msegdi32gdi,
 mseassistiveserver,mseassistiveclient,msegui,mseguiglob,mseglob,
 msegraphutils,mseact,mseshapes,msemenus,msemenuwidgets,msegrids,
 msesimplewidgets,msegraphedits,msetabs,mseeditglob,msegridsglob,msetimer,
 mseedit,mseinplaceedit;

const
 objid_window = 0;
 objid_client = -4;
 msewm_getobject = $003d;
 vt_empty = 0;
 vt_i2 = 2;
 vt_i4 = 3;
 vt_dispatch = 9;

 hr_ok = 0;
 hr_false = 1;
 hr_notimpl = -2147467263;          //hex 80004001
 hr_fail = -2147467259;             //hex 80004005
 hr_invalidarg = -2147024809;       //hex 80070057
 hr_membernotfound = -2147352573;   //hex 80020003

 role_titlebar = $01;
 role_menubar = $02;
 role_alert = $08;
 role_window = $09;
 role_client = $0a;
 role_menupopup = $0b;
 role_menuitem = $0c;
 role_pane = $10;
 role_dialog = $12;
 role_grouping = $14;
 role_table = $18;
 role_statictext = $29;
 role_text = $2a;
 role_pushbutton = $2b;
 role_checkbutton = $2c;
 role_radiobutton = $2d;
 role_progressbar = $30;
 role_slider = $33;
 role_pagetablist = $3c;

 state_unavailable = $00000001;
 state_focused = $00000004;
 state_checked = $00000010;
 state_readonly = $00000040;
 state_invisible = $00008000;
 state_focusable = $00100000;

 event_object_show = $8002;
 event_object_statechange = $800a;
 event_object_namechange = $800c;
 event_object_valuechange = $800e;
 event_object_focus = $8005;

 navdir_next = 5;
 navdir_previous = 6;
 navdir_firstchild = 7;
 navdir_lastchild = 8;

 selflag_takefocus = 1;

type
 tvariantarg = packed record       //VARIANT, 16 bytes (32 bit), 24 (64 bit)
  vt: word;
  res1,res2,res3: word;
  data: array[0..1] of ptruint;
 end;

 IAccessible = interface(IDispatch)
  ['{618736E0-3C3D-11CF-810C-00AA00389B71}']
  function get_accParent(out ppdispParent: IDispatch): hresult; stdcall;
  function get_accChildCount(out pcountChildren: longint): hresult; stdcall;
  function get_accChild(varChild: tvariantarg;
                                out ppdispChild: IDispatch): hresult; stdcall;
  function get_accName(varChild: tvariantarg;
                                out pszName: widestring): hresult; stdcall;
  function get_accValue(varChild: tvariantarg;
                                out pszValue: widestring): hresult; stdcall;
  function get_accDescription(varChild: tvariantarg;
                                out pszDescription: widestring): hresult;
                                                                      stdcall;
  function get_accRole(varChild: tvariantarg;
                                out pvarRole: tvariantarg): hresult; stdcall;
  function get_accState(varChild: tvariantarg;
                                out pvarState: tvariantarg): hresult; stdcall;
  function get_accHelp(varChild: tvariantarg;
                                out pszHelp: widestring): hresult; stdcall;
  function get_accHelpTopic(out pszHelpFile: widestring; varChild: tvariantarg;
                                out pidTopic: longint): hresult; stdcall;
  function get_accKeyboardShortcut(varChild: tvariantarg;
                                out pszKeyboardShortcut: widestring): hresult;
                                                                      stdcall;
  function get_accFocus(out pvarChild: tvariantarg): hresult; stdcall;
  function get_accSelection(out pvarChildren: tvariantarg): hresult; stdcall;
  function get_accDefaultAction(varChild: tvariantarg;
                                out pszDefaultAction: widestring): hresult;
                                                                      stdcall;
  function accSelect(flagsSelect: longint;
                                varChild: tvariantarg): hresult; stdcall;
  function accLocation(out pxLeft: longint; out pyTop: longint;
                       out pcxWidth: longint; out pcyHeight: longint;
                                varChild: tvariantarg): hresult; stdcall;
  function accNavigate(navDir: longint; varStart: tvariantarg;
                                out pvarEndUpAt: tvariantarg): hresult;
                                                                      stdcall;
  function accHitTest(xLeft: longint; yTop: longint;
                                out pvarChild: tvariantarg): hresult; stdcall;
  function accDoDefaultAction(varChild: tvariantarg): hresult; stdcall;
  function put_accName(varChild: tvariantarg;
                                const szName: widestring): hresult; stdcall;
  function put_accValue(varChild: tvariantarg;
                                const szValue: widestring): hresult; stdcall;
 end;

 tmsaaserver = class;

 tmsaaobject = class(tinterfacedobject,iaccessible)
  private
   fserver: tmsaaserver;
   fwidget: twidget;
   fid: int32;
   function defunct(): boolean;
   function isroot(): boolean;
   function resolve(const v: tvariantarg; out aobj: tmsaaobject): hresult;
   function childcount(): int32;
   function childobject(const aindex: int32): tmsaaobject;
   function parentobject(): tmsaaobject;
   function indexinparent(): int32;
   function objhwnd(): hwnd;
   function objname(): msestring;
   function objvalue(): msestring;
   function objdescription(): msestring;
   function objrole(): int32;
   function objstate(): card32;
   function objscreenrect(): rectty;               //device pixels
   function objdefaultaction(): msestring;
  public
   constructor create(const aserver: tmsaaserver; const awidget: twidget;
                                                         const aid: int32);
   //IDispatch
   function GetTypeInfoCount(out count: longint): hresult; stdcall;
   function GetTypeInfo(index,localeid: longint; out typeinfo): hresult;
                                                                      stdcall;
   function GetIDsOfNames(const iid: tguid; names: pointer;
                  namecount,localeid: longint; dispids: pointer): hresult;
                                                                      stdcall;
   function Invoke(dispid: longint; const iid: tguid; localeid: longint;
                   flags: word; var params; varresult,excepinfo,argerr: pointer):
                                                          hresult; stdcall;
   //IAccessible
   function get_accParent(out ppdispParent: IDispatch): hresult; stdcall;
   function get_accChildCount(out pcountChildren: longint): hresult; stdcall;
   function get_accChild(varChild: tvariantarg;
                                out ppdispChild: IDispatch): hresult; stdcall;
   function get_accName(varChild: tvariantarg;
                                out pszName: widestring): hresult; stdcall;
   function get_accValue(varChild: tvariantarg;
                                out pszValue: widestring): hresult; stdcall;
   function get_accDescription(varChild: tvariantarg;
                                out pszDescription: widestring): hresult;
                                                                      stdcall;
   function get_accRole(varChild: tvariantarg;
                                out pvarRole: tvariantarg): hresult; stdcall;
   function get_accState(varChild: tvariantarg;
                                out pvarState: tvariantarg): hresult; stdcall;
   function get_accHelp(varChild: tvariantarg;
                                out pszHelp: widestring): hresult; stdcall;
   function get_accHelpTopic(out pszHelpFile: widestring;
              varChild: tvariantarg; out pidTopic: longint): hresult; stdcall;
   function get_accKeyboardShortcut(varChild: tvariantarg;
                                out pszKeyboardShortcut: widestring): hresult;
                                                                      stdcall;
   function get_accFocus(out pvarChild: tvariantarg): hresult; stdcall;
   function get_accSelection(out pvarChildren: tvariantarg): hresult; stdcall;
   function get_accDefaultAction(varChild: tvariantarg;
                                out pszDefaultAction: widestring): hresult;
                                                                      stdcall;
   function accSelect(flagsSelect: longint;
                                varChild: tvariantarg): hresult; stdcall;
   function accLocation(out pxLeft: longint; out pyTop: longint;
                       out pcxWidth: longint; out pcyHeight: longint;
                                varChild: tvariantarg): hresult; stdcall;
   function accNavigate(navDir: longint; varStart: tvariantarg;
                                out pvarEndUpAt: tvariantarg): hresult;
                                                                      stdcall;
   function accHitTest(xLeft: longint; yTop: longint;
                                out pvarChild: tvariantarg): hresult; stdcall;
   function accDoDefaultAction(varChild: tvariantarg): hresult; stdcall;
   function put_accName(varChild: tvariantarg;
                                const szName: widestring): hresult; stdcall;
   function put_accValue(varChild: tvariantarg;
                                const szValue: widestring): hresult; stdcall;
   property widget: twidget read fwidget;
 end;

 tmsaaserver = class(tcomponent,iassistiveserver)
  private
   fnext: iassistiveserver;
   fobjs: array of tmsaaobject;
   frefs: array of iaccessible;       //keeps the objects alive
   fnextid: int32;
   fstarted: boolean;
   procedure removeobject(const aindex: int32);
  protected
   procedure notification(acomponent: tcomponent;
                                         operation: toperation); override;
  public
   constructor create(aowner: tcomponent); override;
   destructor destroy(); override;
   function start(): boolean;
   procedure stop();
   function objectforwidget(const awidget: twidget): tmsaaobject;
   function objectbyid(const aid: int32): tmsaaobject;
   procedure notify(const aevent: card32; const aobj: tmsaaobject);
   procedure dosysevent(const awindow: winidty; var aevent: syseventty;
                                                    var handled: boolean);
    //iassistiveserver
   procedure doapplicationactivated();
   procedure doapplicationdeactivated();
   procedure dowindowactivated(const sender: iassistiveclient);
   procedure dowindowdeactivated(const sender: iassistiveclient);
   procedure dowindowclosed(const sender: iassistiveclient);
   procedure doenter(const sender: iassistiveclient);
   procedure doactivate(const sender: iassistiveclient);
   procedure dodeactivate(const sender: iassistiveclient);
   procedure doclientmouseevent(const sender: iassistiveclient;
                                          const info: mouseeventinfoty);
   procedure dofocuschanged(const sender: iassistiveclient;
                                const oldwidget,newwidget: iassistiveclient);
   procedure dokeydown(const sender: iassistiveclient;
                                        const info: keyeventinfoty);
   procedure dochange(const sender: iassistiveclient);
   procedure dodbvaluechanged(const sender: iassistiveclientdata);
   procedure dodataentered(const sender: iassistiveclientdata);
   procedure docellevent(const sender: iassistiveclientgrid;
                                      const info: celleventinfoty);
   procedure dogridbordertouched(const sender: iassistiveclientgrid;
                                       const adirection: graphicdirectionty);
   procedure doeditcharenter(const sender: iassistiveclientedit;
                                                const achar: msestring);
   procedure doeditchardelete(const sender: iassistiveclientedit;
                                                const achar: msestring);
   procedure doeditwithdrawn(const sender: iassistiveclientedit);
   procedure doeditindexmoved(const sender: iassistiveclientedit;
                                                const aindex: int32);
   procedure doeditinputmodeset(const sender: iassistiveclientedit;
                                                const amode: editinputmodety);
   procedure doedittextblock(const sender: iassistiveclientedit;
                    const amode: edittextblockmodety; const atext: msestring);
   procedure donavigbordertouched(const sender: iassistiveclient;
                                       const adirection: graphicdirectionty);
   procedure dotabordertouched(const sender: iassistiveclient;
                                                        const adown: boolean);
   procedure doactionexecute(const sender: iassistiveclient;
                            const senderobj: tobject; const info: actioninfoty);
   procedure doitementer(const sender: iassistiveclient;
                            const items: shapeinfoarty; const aindex: integer);
   procedure domenuactivated(const sender: iassistiveclientmenu);
   procedure doitementer(const sender: iassistiveclientmenu;
                         const items: menucellinfoarty; const aindex: integer);
   procedure dodatasetevent(const sender: iassistiveclient;
                const akind: assistivedbeventkindty;
                                  const adataset: pointer);
 end;

 tpopupmenuwidgetcracker = class(tpopupmenuwidget);

 tmsaaautostarter = class
  private
   ftimer: tsimpletimer;
   procedure dotimer(const sender: tobject);
  public
   constructor create();
   destructor destroy(); override;
 end;

var
 server: tmsaaserver;
 lasterror: string;
 autostarter: tmsaaautostarter;

//oleacc.dll, user32.dll

function msaalresultfromobject(const riid: tguid; awparam: wparam;
         punk: iunknown): lresult; stdcall; external 'oleacc.dll'
                                                  name 'LresultFromObject';
function msaaobjectfromwindow(ahwnd: hwnd; dwid: dword; const riid: tguid;
                    out ppvobject: pointer): hresult; stdcall;
                    external 'oleacc.dll' name 'AccessibleObjectFromWindow';
procedure msaanotifywinevent(event: dword; ahwnd: hwnd; idobject: longint;
                    idchild: longint); stdcall; external 'user32.dll'
                                                       name 'NotifyWinEvent';

const
 iid_iaccessible: tguid = '{618736E0-3C3D-11CF-810C-00AA00389B71}';

procedure dbg(const atext: string);
begin
 if msaadebug then begin
  writeln(stderr,'MSAA: '+atext);
 end;
end;

//widget helpers, same rules as in mseatspi

function ac(const w: twidget): iassistiveclient;
begin
 result:= w;
end;

function widgetcaption(const w: twidget): msestring;
var
 i1: int32;
begin
 if w is tcustombutton then begin
  result:= tcustombutton(w).caption;
 end
 else begin
  if w is tcustomlabel then begin
   result:= tcustomlabel(w).caption;
  end
  else begin
   result:= ac(w).getassistivecaption();
  end;
 end;
 for i1:= length(result) downto 1 do begin       //remove hotkey markers
  if result[i1] = '&' then begin
   delete(result,i1,1);
  end;
 end;
end;

function isdialogwidget(const w: twidget;
                              const fl: assistiveflagsty): boolean;
begin
 result:= (asf_toplevel in fl) and not (asf_mainwindow in fl) and
            ((w.window.modal) or (w.window.transientfor <> nil));
end;

function widgethasaction(const w: twidget): boolean;
begin
 result:= (w is tcustombutton) or (w is tcustomdatabutton) or
                                              (w is tcustombooleanedit);
end;

type
 tbuttoncracker = class(tcustombutton);
 tdatabuttoncracker = class(tcustomdatabutton);

procedure widgetdoaction(const w: twidget);
begin
 if (w = nil) or not w.enabled then begin
  exit;
 end;
 if w is tcustombooleanedit then begin
  with tcustombooleanedit(w) do begin
   if not readonly then begin
    value:= not value;
   end;
  end;
 end
 else begin
  if w is tcustombutton then begin
   tbuttoncracker(w).doexecute();
  end
  else begin
   if w is tcustomdatabutton then begin
    tdatabuttoncracker(w).doexecute();
   end;
  end;
 end;
end;

function applicationname(): string;
begin
 result:= changefileext(extractfilename(paramstr(0)),'');
end;

//variant helpers

procedure clearvariant(out v: tvariantarg);
begin
 fillchar(v,sizeof(v),0);
end;

procedure setvarint(out v: tvariantarg; const avalue: int32);
begin
 fillchar(v,sizeof(v),0);
 v.vt:= vt_i4;
 v.data[0]:= ptruint(card32(avalue));
end;

procedure setvarobject(out v: tvariantarg; const aobj: tmsaaobject);
var
 acc: iaccessible;
 disp: idispatch;
begin
 fillchar(v,sizeof(v),0);
 if aobj <> nil then begin
  acc:= aobj;
  disp:= acc;
  v.vt:= vt_dispatch;
  v.data[0]:= ptruint(pointer(disp));
  pointer(disp):= nil;                //the reference goes to the caller
 end;
end;

function varint(const v: tvariantarg; out avalue: int32): boolean;
begin
 result:= (v.vt = vt_i4) or (v.vt = vt_i2);
 if result then begin
  avalue:= int32(card32(v.data[0] and $ffffffff));
 end
 else begin
  avalue:= 0;
 end;
end;

{ tmsaaobject }

constructor tmsaaobject.create(const aserver: tmsaaserver;
                                 const awidget: twidget; const aid: int32);
begin
 fserver:= aserver;
 fwidget:= awidget;
 fid:= aid;
 inherited create();
end;

function tmsaaobject.defunct(): boolean;
begin
 result:= (fserver = nil) or (fwidget = nil);
end;

function tmsaaobject.isroot(): boolean;
begin
 result:= (fwidget <> nil) and (asf_toplevel in ac(fwidget).getassistiveflags());
end;

function tmsaaobject.resolve(const v: tvariantarg;
                                           out aobj: tmsaaobject): hresult;
          //child id: 0 = self, > 0 = index of the child + 1,
          //< 0 = unique id of an object (used by the events)
var
 i1: int32;
begin
 aobj:= nil;
 result:= hr_fail;
 if defunct() then begin
  exit;
 end;
 if not varint(v,i1) then begin
  result:= hr_invalidarg;
  exit;
 end;
 if i1 = 0 then begin
  aobj:= self;
 end
 else begin
  if i1 > 0 then begin
   aobj:= childobject(i1-1);
  end
  else begin
   aobj:= fserver.objectbyid(-i1);
  end;
 end;
 if (aobj = nil) or aobj.defunct() then begin
  aobj:= nil;
  result:= hr_invalidarg;
 end
 else begin
  result:= hr_ok;
 end;
end;

function tmsaaobject.childcount(): int32;
begin
 result:= 0;
 if not defunct() then begin
  result:= fwidget.widgetcount;
 end;
end;

function tmsaaobject.childobject(const aindex: int32): tmsaaobject;
begin
 result:= nil;
 if not defunct() and (aindex >= 0) and (aindex < fwidget.widgetcount) then begin
  result:= fserver.objectforwidget(fwidget.widgets[aindex]);
 end;
end;

function tmsaaobject.parentobject(): tmsaaobject;
begin
 result:= nil;
 if not defunct() and not isroot() and (fwidget.parentwidget <> nil) then begin
  result:= fserver.objectforwidget(fwidget.parentwidget);
 end;
end;

function tmsaaobject.indexinparent(): int32;
var
 i1: int32;
 p: twidget;
begin
 result:= -1;
 if not defunct() and not isroot() then begin
  p:= fwidget.parentwidget;
  if p <> nil then begin
   for i1:= 0 to p.widgetcount-1 do begin
    if p.widgets[i1] = fwidget then begin
     result:= i1;
     break;
    end;
   end;
  end;
 end;
end;

function tmsaaobject.objhwnd(): hwnd;
begin
 result:= 0;
 if not defunct() and (fwidget.window <> nil) then begin
  result:= hwnd(fwidget.window.winid);
 end;
end;

function tmsaaobject.objname(): msestring;
begin
 result:= '';
 if not defunct() then begin
  result:= widgetcaption(fwidget);
  if result = '' then begin
   result:= ac(fwidget).getassistivename();
  end;
  if (result = '') and isroot() then begin
   result:= msestring(applicationname());
  end;
 end;
end;

function tmsaaobject.objvalue(): msestring;
var
 fl: assistiveflagsty;
begin
 result:= '';
 if not defunct() then begin
  fl:= ac(fwidget).getassistiveflags();
  if asf_textedit in fl then begin
   result:= ac(fwidget).getassistivetext();
  end;
 end;
end;

function tmsaaobject.objdescription(): msestring;
begin
 result:= '';
 if not defunct() then begin
  if asf_message in ac(fwidget).getassistiveflags() then begin
   result:= ac(fwidget).getassistivetext();      //text of a message box
  end
  else begin
   result:= ac(fwidget).getassistivehint();
  end;
 end;
end;

function tmsaaobject.objrole(): int32;
var
 fl: assistiveflagsty;
 w: twidget;
begin
 result:= role_pane;
 if defunct() then begin
  exit;
 end;
 w:= fwidget;
 if w is tpopupmenuwidget then begin
  if mlo_main in tpopupmenuwidgetcracker(w).flayout.options then begin
   result:= role_menubar;
  end
  else begin
   result:= role_menupopup;
  end;
  exit;
 end;
 if w is tcustomtabbar then begin
  result:= role_pagetablist;
  exit;
 end;
 fl:= ac(w).getassistiveflags();
 if not (asf_toplevel in fl) and (w is tcustombooleanedit) then begin
  if w is tcustombooleaneditradio then begin
   result:= role_radiobutton;
  end
  else begin
   result:= role_checkbutton;
  end;
  exit;
 end;
 if asf_toplevel in fl then begin
  if asf_message in fl then begin
   result:= role_alert;
  end
  else begin
   if isdialogwidget(w,fl) then begin
    result:= role_dialog;
   end
   else begin
    result:= role_client;
   end;
  end;
 end
 else begin
  if (asf_button in fl) or (w is tcustombutton) then begin
   result:= role_pushbutton;
  end
  else begin
   if asf_textedit in fl then begin
    result:= role_text;
   end
   else begin
    if (asf_grid in fl) or (asf_widgetgrid in fl) then begin
     result:= role_table;
    end
    else begin
     if (asf_dispwidget in fl) or (w is tcustomlabel) or
        ((w.widgetcount = 0) and (widgetcaption(w) <> '')) then begin
      result:= role_statictext;
     end
     else begin
      result:= role_pane;
     end;
    end;
   end;
  end;
 end;
end;

function tmsaaobject.objstate(): card32;
var
 fl: assistiveflagsty;
begin
 result:= 0;
 if defunct() then begin
  exit;
 end;
 fl:= ac(fwidget).getassistiveflags();
 if asf_disabled in fl then begin
  result:= result or state_unavailable;
 end;
 if fwidget.canfocus() then begin
  result:= result or state_focusable;
 end;
 if asf_focused in fl then begin
  result:= result or state_focused;
 end;
 if not fwidget.showing then begin
  result:= result or state_invisible;
 end;
 if asf_textedit in fl then begin
  if asf_readonly in fl then begin
   result:= result or state_readonly;
  end;
 end;
 if (fwidget is tcustombooleanedit) and tcustombooleanedit(fwidget).value then begin
  result:= result or state_checked;
 end;
end;

function tmsaaobject.objscreenrect(): rectty;
begin
 if defunct() then begin
  result:= nullrect;
 end
 else begin
  result:= windevrect(fwidget.widgetscreenrect);
 end;
end;

function tmsaaobject.objdefaultaction(): msestring;
begin
 result:= '';
 if not defunct() and widgethasaction(fwidget) then begin
  if fwidget is tcustombooleanedit then begin
   result:= 'Toggle';
  end
  else begin
   result:= 'Press';
  end;
 end;
end;

//IDispatch, not used by MSAA clients

function tmsaaobject.GetTypeInfoCount(out count: longint): hresult; stdcall;
begin
 count:= 0;
 result:= hr_ok;
end;

function tmsaaobject.GetTypeInfo(index,localeid: longint;
                                              out typeinfo): hresult; stdcall;
begin
 pointer(typeinfo):= nil;
 result:= hr_notimpl;
end;

function tmsaaobject.GetIDsOfNames(const iid: tguid; names: pointer;
                  namecount,localeid: longint; dispids: pointer): hresult;
                                                                      stdcall;
begin
 result:= hr_notimpl;
end;

function tmsaaobject.Invoke(dispid: longint; const iid: tguid;
                    localeid: longint; flags: word; var params;
                    varresult,excepinfo,argerr: pointer): hresult; stdcall;
begin
 result:= hr_notimpl;
end;

//IAccessible

function tmsaaobject.get_accParent(out ppdispParent: IDispatch): hresult;
                                                                      stdcall;
var
 o1: tmsaaobject;
 acc: iaccessible;
 po1: pointer;
begin
 dbg('get_accParent id '+inttostr(fid));
 ppdispparent:= nil;
 result:= hr_fail;
 if defunct() then begin
  exit;
 end;
 if isroot() then begin                       //the system window object
  po1:= nil;
  result:= msaaobjectfromwindow(objhwnd(),objid_window,iid_iaccessible,po1);
  if (result = hr_ok) and (po1 <> nil) then begin
   pointer(ppdispparent):= po1;               //reference goes to the caller
  end
  else begin
   result:= hr_false;
  end;
 end
 else begin
  o1:= parentobject();
  if o1 <> nil then begin
   acc:= o1;
   ppdispparent:= acc;
   result:= hr_ok;
  end
  else begin
   result:= hr_false;
  end;
 end;
end;

function tmsaaobject.get_accChildCount(out pcountChildren: longint): hresult;
                                                                      stdcall;
begin
 pcountchildren:= childcount();
 result:= hr_ok;
end;

function tmsaaobject.get_accChild(varChild: tvariantarg;
                                out ppdispChild: IDispatch): hresult; stdcall;
var
 o1: tmsaaobject;
 acc: iaccessible;
 i1: int32;
begin
 dbg('get_accChild id '+inttostr(fid));
 ppdispchild:= nil;
 result:= hr_invalidarg;
 if defunct() then begin
  result:= hr_fail;
  exit;
 end;
 if varint(varchild,i1) and (i1 = 0) then begin
  result:= hr_false;                          //self is not a child
  exit;
 end;
 result:= resolve(varchild,o1);
 if result = hr_ok then begin
  acc:= o1;
  ppdispchild:= acc;
 end;
end;

function tmsaaobject.get_accName(varChild: tvariantarg;
                                out pszName: widestring): hresult; stdcall;
var
 o1: tmsaaobject;
begin
 pszname:= '';
 result:= resolve(varchild,o1);
 if result = hr_ok then begin
  pszname:= o1.objname();
  dbg('get_accName id '+inttostr(o1.fid)+' '+string(o1.objname()));
  if pszname = '' then begin
   result:= hr_false;
  end;
 end;
end;

function tmsaaobject.get_accValue(varChild: tvariantarg;
                                out pszValue: widestring): hresult; stdcall;
var
 o1: tmsaaobject;
begin
 pszvalue:= '';
 result:= resolve(varchild,o1);
 if result = hr_ok then begin
  pszvalue:= o1.objvalue();
  dbg('get_accValue id '+inttostr(o1.fid)+' '+string(o1.objvalue()));
  if pszvalue = '' then begin
   result:= hr_false;
  end;
 end;
end;

function tmsaaobject.get_accDescription(varChild: tvariantarg;
                                out pszDescription: widestring): hresult;
                                                                      stdcall;
var
 o1: tmsaaobject;
begin
 pszdescription:= '';
 result:= resolve(varchild,o1);
 if result = hr_ok then begin
  pszdescription:= o1.objdescription();
  if pszdescription = '' then begin
   result:= hr_false;
  end;
 end;
end;

function tmsaaobject.get_accRole(varChild: tvariantarg;
                                out pvarRole: tvariantarg): hresult; stdcall;
var
 o1: tmsaaobject;
begin
 clearvariant(pvarrole);
 result:= resolve(varchild,o1);
 if result = hr_ok then begin
  setvarint(pvarrole,o1.objrole());
  dbg('get_accRole id '+inttostr(o1.fid)+' '+inttostr(o1.objrole()));
 end;
end;

function tmsaaobject.get_accState(varChild: tvariantarg;
                                out pvarState: tvariantarg): hresult; stdcall;
var
 o1: tmsaaobject;
begin
 clearvariant(pvarstate);
 result:= resolve(varchild,o1);
 if result = hr_ok then begin
  setvarint(pvarstate,int32(o1.objstate()));
 end;
end;

function tmsaaobject.get_accHelp(varChild: tvariantarg;
                                out pszHelp: widestring): hresult; stdcall;
begin
 pszhelp:= '';
 result:= hr_false;
end;

function tmsaaobject.get_accHelpTopic(out pszHelpFile: widestring;
                  varChild: tvariantarg; out pidTopic: longint): hresult;
                                                                      stdcall;
begin
 pszhelpfile:= '';
 pidtopic:= 0;
 result:= hr_membernotfound;
end;

function tmsaaobject.get_accKeyboardShortcut(varChild: tvariantarg;
                                out pszKeyboardShortcut: widestring): hresult;
                                                                      stdcall;
begin
 pszkeyboardshortcut:= '';
 result:= hr_false;
end;

function tmsaaobject.get_accFocus(out pvarChild: tvariantarg): hresult;
                                                                      stdcall;
var
 w,w1: twidget;
 o1: tmsaaobject;
begin
 dbg('get_accFocus id '+inttostr(fid));
 clearvariant(pvarchild);
 result:= hr_false;
 if defunct() then begin
  result:= hr_fail;
  exit;
 end;
 w:= nil;
 if fwidget.window <> nil then begin
  w:= fwidget.window.focusedwidget;
 end;
 if w = fwidget then begin
  setvarint(pvarchild,0);                       //self
  result:= hr_ok;
  exit;
 end;
 w1:= w;
 while (w1 <> nil) and (w1 <> fwidget) do begin  //is w a descendant?
  w1:= w1.parentwidget;
 end;
 if w1 <> nil then begin
  o1:= fserver.objectforwidget(w);
  if o1 <> nil then begin
   setvarobject(pvarchild,o1);
   result:= hr_ok;
  end;
 end;
end;

function tmsaaobject.get_accSelection(out pvarChildren: tvariantarg): hresult;
                                                                      stdcall;
begin
 clearvariant(pvarchildren);
 result:= hr_false;
end;

function tmsaaobject.get_accDefaultAction(varChild: tvariantarg;
                                out pszDefaultAction: widestring): hresult;
                                                                      stdcall;
var
 o1: tmsaaobject;
begin
 pszdefaultaction:= '';
 result:= resolve(varchild,o1);
 if result = hr_ok then begin
  pszdefaultaction:= o1.objdefaultaction();
  if pszdefaultaction = '' then begin
   result:= hr_false;
  end;
 end;
end;

function tmsaaobject.accSelect(flagsSelect: longint;
                                varChild: tvariantarg): hresult; stdcall;
var
 o1: tmsaaobject;
begin
 result:= resolve(varchild,o1);
 if result = hr_ok then begin
  result:= hr_false;
  if (flagsselect and selflag_takefocus <> 0) and o1.fwidget.canfocus() then begin
   o1.fwidget.setfocus();
   result:= hr_ok;
  end;
 end;
end;

function tmsaaobject.accLocation(out pxLeft: longint; out pyTop: longint;
                       out pcxWidth: longint; out pcyHeight: longint;
                                varChild: tvariantarg): hresult; stdcall;
var
 o1: tmsaaobject;
 rect1: rectty;
begin
 pxleft:= 0;
 pytop:= 0;
 pcxwidth:= 0;
 pcyheight:= 0;
 result:= resolve(varchild,o1);
 if result = hr_ok then begin
  rect1:= o1.objscreenrect();
  pxleft:= rect1.x;
  pytop:= rect1.y;
  pcxwidth:= rect1.cx;
  pcyheight:= rect1.cy;
  dbg('accLocation id '+inttostr(o1.fid)+' '+inttostr(rect1.x)+','+
         inttostr(rect1.y)+' '+inttostr(rect1.cx)+'x'+inttostr(rect1.cy));
 end;
end;

function tmsaaobject.accNavigate(navDir: longint; varStart: tvariantarg;
                                out pvarEndUpAt: tvariantarg): hresult;
                                                                      stdcall;
var
 o1,o2: tmsaaobject;
 i1: int32;
begin
 dbg('accNavigate id '+inttostr(fid)+' dir '+inttostr(navdir));
 clearvariant(pvarendupat);
 result:= resolve(varstart,o1);
 if result <> hr_ok then begin
  exit;
 end;
 o2:= nil;
 case navdir of
  navdir_firstchild: begin
   o2:= o1.childobject(0);
  end;
  navdir_lastchild: begin
   o2:= o1.childobject(o1.childcount()-1);
  end;
  navdir_next,navdir_previous: begin
   i1:= o1.indexinparent();
   if i1 >= 0 then begin
    if navdir = navdir_next then begin
     inc(i1);
    end
    else begin
     dec(i1);
    end;
    o2:= o1.parentobject().childobject(i1);
   end;
  end;
 end;
 if (o2 <> nil) and not o2.defunct() then begin
  setvarobject(pvarendupat,o2);
  result:= hr_ok;
 end
 else begin
  result:= hr_false;
 end;
end;

function tmsaaobject.accHitTest(xLeft: longint; yTop: longint;
                                out pvarChild: tvariantarg): hresult; stdcall;
var
 pt1: pointty;
 rect1: rectty;
 w: twidget;
begin
 clearvariant(pvarchild);
 result:= hr_false;
 if defunct() then begin
  result:= hr_fail;
  exit;
 end;
 pt1:= winlogpoint(makepoint(xleft,ytop));
 rect1:= fwidget.widgetscreenrect;
 if pointinrect(pt1,rect1) then begin
  w:= fwidget.widgetatpos(subpoint(pt1,rect1.pos));
  if (w = nil) or (w = fwidget) then begin
   setvarint(pvarchild,0);                     //self
  end
  else begin
   setvarobject(pvarchild,fserver.objectforwidget(w));
  end;
  result:= hr_ok;
 end;
end;

function tmsaaobject.accDoDefaultAction(varChild: tvariantarg): hresult;
                                                                      stdcall;
var
 o1: tmsaaobject;
begin
 result:= resolve(varchild,o1);
 if result = hr_ok then begin
  if widgethasaction(o1.fwidget) then begin
   widgetdoaction(o1.fwidget);
  end
  else begin
   result:= hr_false;
  end;
 end;
end;

function tmsaaobject.put_accName(varChild: tvariantarg;
                                const szName: widestring): hresult; stdcall;
begin
 result:= hr_notimpl;
end;

function tmsaaobject.put_accValue(varChild: tvariantarg;
                                const szValue: widestring): hresult; stdcall;
begin
 result:= hr_notimpl;
end;

{ tmsaaserver }

constructor tmsaaserver.create(aowner: tcomponent);
begin
 fnextid:= 1;
 inherited;
end;

destructor tmsaaserver.destroy();
begin
 stop();
 inherited;
end;

function tmsaaserver.start(): boolean;
begin
 result:= fstarted;
 if not result then begin
  coinitialize(nil);
  application.registersyseventhandler(@dosysevent);
  fnext:= assistiveserver;                      //chain
  assistiveserver:= self;
  fstarted:= true;
  result:= true;
 end;
end;

procedure tmsaaserver.stop();
var
 i1: int32;
begin
 if fstarted then begin
  fstarted:= false;
  if iassistiveserver(self) = assistiveserver then begin
   assistiveserver:= fnext;
  end;
  fnext:= nil;
  if application <> nil then begin
   application.unregistersyseventhandler(@dosysevent);
  end;
 end;
 for i1:= 0 to high(fobjs) do begin
  fobjs[i1].fserver:= nil;                      //clients may keep references
  fobjs[i1].fwidget:= nil;
 end;
 fobjs:= nil;
 frefs:= nil;
end;

procedure tmsaaserver.removeobject(const aindex: int32);
var
 i1: int32;
begin
 i1:= high(fobjs);
 fobjs[aindex].fwidget:= nil;
 fobjs[aindex]:= fobjs[i1];
 frefs[aindex]:= nil;                  //release, can free the object
 frefs[aindex]:= frefs[i1];
 frefs[i1]:= nil;
 setlength(fobjs,i1);
 setlength(frefs,i1);
end;

procedure tmsaaserver.notification(acomponent: tcomponent;
                                                   operation: toperation);
var
 i1: int32;
begin
 inherited;
 if operation = opremove then begin
  for i1:= high(fobjs) downto 0 do begin
   if fobjs[i1].fwidget = acomponent then begin
    removeobject(i1);
   end;
  end;
 end;
end;

function tmsaaserver.objectforwidget(const awidget: twidget): tmsaaobject;
var
 i1: int32;
begin
 result:= nil;
 if (awidget <> nil) and fstarted then begin
  for i1:= 0 to high(fobjs) do begin
   if fobjs[i1].fwidget = awidget then begin
    result:= fobjs[i1];
    exit;
   end;
  end;
  result:= tmsaaobject.create(self,awidget,fnextid);
  inc(fnextid);
  setlength(fobjs,length(fobjs)+1);
  setlength(frefs,length(frefs)+1);
  fobjs[high(fobjs)]:= result;
  frefs[high(frefs)]:= result;                  //first reference
  awidget.freenotification(self);
 end;
end;

function tmsaaserver.objectbyid(const aid: int32): tmsaaobject;
var
 i1: int32;
begin
 result:= nil;
 for i1:= 0 to high(fobjs) do begin
  if fobjs[i1].fid = aid then begin
   result:= fobjs[i1];
   exit;
  end;
 end;
end;

procedure tmsaaserver.notify(const aevent: card32; const aobj: tmsaaobject);
var
 i1: int32;
begin
 if (aobj <> nil) and not aobj.defunct() and (aobj.objhwnd() <> 0) then begin
  if aobj.isroot() then begin
   i1:= 0;
  end
  else begin
   i1:= -aobj.fid;
  end;
  dbg('event '+inttohex(aevent,4)+' id '+inttostr(aobj.fid));
  msaanotifywinevent(aevent,aobj.objhwnd(),objid_client,i1);
 end;
end;

procedure tmsaaserver.dosysevent(const awindow: winidty;
                                  var aevent: syseventty; var handled: boolean);
var
 i1: int32;
 w: twidget;
 o1: tmsaaobject;
 acc: iaccessible;
begin
 if (aevent.umsg = msewm_getobject) and (int32(aevent.lparam) = objid_client) and
                                                               fstarted then begin
  for i1:= 0 to application.windowcount-1 do begin
   if application.windows[i1].winid = awindow then begin
    w:= application.windows[i1].owner;
    if (w <> nil) and (asf_toplevel in ac(w).getassistiveflags()) then begin
     o1:= objectforwidget(w);
     if o1 <> nil then begin
      try
       acc:= o1;
       aevent.lresult:= msaalresultfromobject(iid_iaccessible,aevent.wparam,
                                                                       acc);
       handled:= true;
       dbg('WM_GETOBJECT window '+inttostr(awindow)+' lresult '+
                                                inttostr(aevent.lresult));
      except
       on e: exception do begin
        lasterror:= e.message;
        dbg('WM_GETOBJECT '+e.message);
       end;
      end;
     end;
    end;
    break;
   end;
  end;
 end;
end;

//iassistiveserver, events are forwarded to the previous server

procedure tmsaaserver.doapplicationactivated();
begin
 if fnext <> nil then begin
  fnext.doapplicationactivated();
 end;
end;

procedure tmsaaserver.doapplicationdeactivated();
begin
 if fnext <> nil then begin
  fnext.doapplicationdeactivated();
 end;
end;

procedure tmsaaserver.dowindowactivated(const sender: iassistiveclient);
var
 w1: twidget;
begin
 if (sender <> nil) and (sender.getassistivewidget() <> nil) then begin
  w1:= twidget(sender.getassistivewidget()).window.focusedwidget;
  if w1 <> nil then begin                //announce the focused widget again
   notify(event_object_focus,objectforwidget(w1));
  end;
 end;
 if fnext <> nil then begin
  fnext.dowindowactivated(sender);
 end;
end;

procedure tmsaaserver.dowindowdeactivated(const sender: iassistiveclient);
begin
 if fnext <> nil then begin
  fnext.dowindowdeactivated(sender);
 end;
end;

procedure tmsaaserver.dowindowclosed(const sender: iassistiveclient);
begin
 if fnext <> nil then begin
  fnext.dowindowclosed(sender);
 end;
end;

procedure tmsaaserver.doenter(const sender: iassistiveclient);
begin
 if fnext <> nil then begin
  fnext.doenter(sender);
 end;
end;

procedure tmsaaserver.doactivate(const sender: iassistiveclient);
begin
 if fnext <> nil then begin
  fnext.doactivate(sender);
 end;
end;

procedure tmsaaserver.dodeactivate(const sender: iassistiveclient);
begin
 if fnext <> nil then begin
  fnext.dodeactivate(sender);
 end;
end;

procedure tmsaaserver.doclientmouseevent(const sender: iassistiveclient;
                                          const info: mouseeventinfoty);
begin
 if fnext <> nil then begin
  fnext.doclientmouseevent(sender,info);
 end;
end;

procedure tmsaaserver.dofocuschanged(const sender: iassistiveclient;
                                const oldwidget,newwidget: iassistiveclient);
begin
 dbg('dofocuschanged');
 if (newwidget <> nil) and (newwidget.getassistivewidget() <> nil) then begin
  notify(event_object_focus,
               objectforwidget(twidget(newwidget.getassistivewidget())));
 end;
 if fnext <> nil then begin
  fnext.dofocuschanged(sender,oldwidget,newwidget);
 end;
end;

procedure tmsaaserver.dokeydown(const sender: iassistiveclient;
                                        const info: keyeventinfoty);
begin
 if fnext <> nil then begin
  fnext.dokeydown(sender,info);
 end;
end;

procedure tmsaaserver.dochange(const sender: iassistiveclient);
var
 w1: twidget;
begin
 if (sender <> nil) and (sender.getassistivewidget() <> nil) then begin
  w1:= twidget(sender.getassistivewidget());
  if w1 is tcustombooleanedit then begin       //check box, radio button
   notify(event_object_statechange,objectforwidget(w1));
  end;
 end;
 if fnext <> nil then begin
  fnext.dochange(sender);
 end;
end;

procedure tmsaaserver.dodbvaluechanged(const sender: iassistiveclientdata);
begin
 if fnext <> nil then begin
  fnext.dodbvaluechanged(sender);
 end;
end;

procedure tmsaaserver.dodataentered(const sender: iassistiveclientdata);
begin
 if fnext <> nil then begin
  fnext.dodataentered(sender);
 end;
end;

procedure tmsaaserver.docellevent(const sender: iassistiveclientgrid;
                                      const info: celleventinfoty);
begin
 if fnext <> nil then begin
  fnext.docellevent(sender,info);
 end;
end;

procedure tmsaaserver.dogridbordertouched(const sender: iassistiveclientgrid;
                                       const adirection: graphicdirectionty);
begin
 if fnext <> nil then begin
  fnext.dogridbordertouched(sender,adirection);
 end;
end;

procedure tmsaaserver.doeditcharenter(const sender: iassistiveclientedit;
                                                const achar: msestring);
begin
 if fnext <> nil then begin
  fnext.doeditcharenter(sender,achar);
 end;
end;

procedure tmsaaserver.doeditchardelete(const sender: iassistiveclientedit;
                                                const achar: msestring);
begin
 if fnext <> nil then begin
  fnext.doeditchardelete(sender,achar);
 end;
end;

procedure tmsaaserver.doeditwithdrawn(const sender: iassistiveclientedit);
begin
 if fnext <> nil then begin
  fnext.doeditwithdrawn(sender);
 end;
end;

procedure tmsaaserver.doeditindexmoved(const sender: iassistiveclientedit;
                                                const aindex: int32);
begin
 if fnext <> nil then begin
  fnext.doeditindexmoved(sender,aindex);
 end;
end;

procedure tmsaaserver.doeditinputmodeset(const sender: iassistiveclientedit;
                                                const amode: editinputmodety);
begin
 if fnext <> nil then begin
  fnext.doeditinputmodeset(sender,amode);
 end;
end;

procedure tmsaaserver.doedittextblock(const sender: iassistiveclientedit;
                    const amode: edittextblockmodety; const atext: msestring);
begin
 if fnext <> nil then begin
  fnext.doedittextblock(sender,amode,atext);
 end;
end;

procedure tmsaaserver.donavigbordertouched(const sender: iassistiveclient;
                                       const adirection: graphicdirectionty);
begin
 if fnext <> nil then begin
  fnext.donavigbordertouched(sender,adirection);
 end;
end;

procedure tmsaaserver.dotabordertouched(const sender: iassistiveclient;
                                                        const adown: boolean);
begin
 if fnext <> nil then begin
  fnext.dotabordertouched(sender,adown);
 end;
end;

procedure tmsaaserver.doactionexecute(const sender: iassistiveclient;
                            const senderobj: tobject; const info: actioninfoty);
begin
 if fnext <> nil then begin
  fnext.doactionexecute(sender,senderobj,info);
 end;
end;

procedure tmsaaserver.doitementer(const sender: iassistiveclient;
                            const items: shapeinfoarty; const aindex: integer);
begin
 if fnext <> nil then begin
  fnext.doitementer(sender,items,aindex);
 end;
end;

procedure tmsaaserver.domenuactivated(const sender: iassistiveclientmenu);
begin
 if fnext <> nil then begin
  fnext.domenuactivated(sender);
 end;
end;

procedure tmsaaserver.doitementer(const sender: iassistiveclientmenu;
                         const items: menucellinfoarty; const aindex: integer);
begin
 if fnext <> nil then begin
  fnext.doitementer(sender,items,aindex);
 end;
end;

procedure tmsaaserver.dodatasetevent(const sender: iassistiveclient;
                const akind: assistivedbeventkindty;
                                  const adataset: pointer);
begin
 if fnext <> nil then begin
  fnext.dodatasetevent(sender,akind,adataset);
 end;
end;

{ tmsaaautostarter }

constructor tmsaaautostarter.create();
begin
 ftimer:= tsimpletimer.create(100000,@dotimer,true,[to_single]);
end;

destructor tmsaaautostarter.destroy();
begin
 ftimer.free();
 inherited;
end;

procedure tmsaaautostarter.dotimer(const sender: tobject);
begin
 if not msaaenable() then begin
  writeln(stderr,'MSAA: '+msaalasterror());
 end;
end;

//public interface

function msaaenable(): boolean;
begin
 if server = nil then begin
  server:= tmsaaserver.create(nil);
 end;
 result:= server.start();
end;

procedure msaadisable();
begin
 if server <> nil then begin
  server.stop();
 end;
end;

function msaaenabled(): boolean;
begin
 result:= (server <> nil) and server.fstarted;
end;

function msaalasterror(): string;
begin
 result:= lasterror;
end;

initialization
 if getenvironmentvariable('MSEMSAADEBUG') = '1' then begin
  msaadebug:= true;
 end;
 if getenvironmentvariable('MSEMSAA') <> '0' then begin
  autostarter:= tmsaaautostarter.create();
 end;
finalization
 freeandnil(autostarter);
 server.free();
end.
