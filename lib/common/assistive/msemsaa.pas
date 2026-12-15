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
  Menu bars, popup menus and menu items, tab bars and their tabs are virtual
  objects.

  Text edits also implement IAccessibleEx and the UI Automation text
  pattern (caret, selection, character, word and line ranges), so Narrator
  can speak caret and word movement. MSEMSAAUIA=0 switches this off.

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
 msaauia: boolean = true;         //IAccessibleEx text pattern for edits

implementation
uses
 windows,activex,classes,mclasses,sysutils,mseguiintf,msegdi32gdi,
 mseassistiveserver,mseassistiveclient,mseapplication,msegui,mseguiglob,mseglob,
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
 hr_nointerface = -2147467262;      //hex 80004002

 uia_textpatternid = 10014;
 uia_istextpatternavailableid = 30040;
 uia_controltypepropertyid = 30003;
 uia_editcontroltypeid = 50004;
 uia_text_textselectionchangedevent = 20014;
 uia_text_textchangedevent = 20015;
 vt_bool = 11;
 vt_r8 = 5;
 vt_unknown = 13;

 tu_character = 0;
 tu_word = 2;
 tu_line = 3;
 tu_paragraph = 4;

 role_titlebar = $01;
 role_columnheader = $19;
 role_cell = $1d;
 role_menubar = $02;
 role_alert = $08;
 role_window = $09;
 role_client = $0a;
 role_menupopup = $0b;
 role_menuitem = $0c;
 role_separator = $15;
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
 role_pagetab = $25;
 role_pagetablist = $3c;

 state_unavailable = $00000001;
 state_selected = $00000002;
 state_focused = $00000004;
 state_checked = $00000010;
 state_readonly = $00000040;
 state_invisible = $00008000;
 state_offscreen = $00010000;
 state_focusable = $00100000;
 state_selectable = $00200000;
 state_haspopup = $40000000;

 event_system_alert = $0002;
 event_system_foreground = $0003;
 event_system_dialogstart = $0010;
 event_system_menustart = $0004;
 event_system_menupopupstart = $0006;
 event_object_show = $8002;
 event_object_statechange = $800a;
 event_object_namechange = $800c;
 event_object_valuechange = $800e;
 event_object_textselectionchanged = $8014;
 event_object_focus = $8005;
 event_object_selection = $8006;

 navdir_next = 5;
 navdir_previous = 6;
 navdir_firstchild = 7;
 navdir_lastchild = 8;

 selflag_takefocus = 1;
 selflag_takeselection = 2;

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

 //UI Automation interfaces (IAccessibleEx, text pattern)
{$interfaces com}

 imsaccessibleex = interface;
 imstextrange = interface;

 imsserviceprovider = interface(iunknown)
  ['{6D5140C1-7436-11CE-8034-00AA006009FA}']
  function QueryService(const guidservice: tguid; const riid: tguid;
                                  out ppvobject: pointer): hresult; stdcall;
 end;

 imsrawprovider = interface(iunknown)
  ['{D6DD68D1-86FD-4332-8666-9ABEDEA2D24C}']
  function get_ProviderOptions(out pretval: int32): hresult; stdcall;
  function GetPatternProvider(patternid: int32;
                                  out pretval: iunknown): hresult; stdcall;
  function GetPropertyValue(propertyid: int32;
                                  out pretval: tvariantarg): hresult; stdcall;
  function get_HostRawElementProvider(out pretval: pointer): hresult; stdcall;
 end;

 imsaccessibleex = interface(iunknown)
  ['{F8B80ADA-2C44-48D0-89BE-5FF23C9CD875}']
  function GetObjectForChild(idchild: int32;
                             out pretval: imsaccessibleex): hresult; stdcall;
  function GetIAccessiblePair(out ppacc: iaccessible;
                                         out pidchild: int32): hresult; stdcall;
  function GetRuntimeId(out pretval: pointer): hresult; stdcall;
  function ConvertReturnedElement(const pin: imsrawprovider;
                             out ppretvalout: imsaccessibleex): hresult; stdcall;
 end;

 tuiapoint = record
  x,y: double;
 end;

 imstextprovider = interface(iunknown)
  ['{3589C92C-63F3-4367-99BB-ADA653B77CF2}']
  function GetSelection(out pretval: pointer): hresult; stdcall;
  function GetVisibleRanges(out pretval: pointer): hresult; stdcall;
  function RangeFromChild(const childelement: imsrawprovider;
                             out pretval: imstextrange): hresult; stdcall;
  function RangeFromPoint(point: tuiapoint;
                             out pretval: imstextrange): hresult; stdcall;
  function get_DocumentRange(out pretval: imstextrange): hresult; stdcall;
  function get_SupportedTextSelection(out pretval: int32): hresult; stdcall;
 end;

 imstextrange = interface(iunknown)
  ['{5347AD7B-C355-46F8-AFF5-909033582F63}']
  function Clone(out pretval: imstextrange): hresult; stdcall;
  function Compare(const range: imstextrange;
                                      out pretval: int32): hresult; stdcall;
  function CompareEndpoints(endpoint: int32; const targetrange: imstextrange;
                    targetendpoint: int32; out pretval: int32): hresult; stdcall;
  function ExpandToEnclosingUnit(aunit: int32): hresult; stdcall;
  function FindAttribute(attributeid: int32; val: tvariantarg;
              backward: int32; out pretval: imstextrange): hresult; stdcall;
  function FindText(const atext: widestring; backward: int32;
              ignorecase: int32; out pretval: imstextrange): hresult; stdcall;
  function GetAttributeValue(attributeid: int32;
                                  out pretval: tvariantarg): hresult; stdcall;
  function GetBoundingRectangles(out pretval: pointer): hresult; stdcall;
  function GetEnclosingElement(out pretval: imsrawprovider): hresult; stdcall;
  function GetText(maxlength: int32; out pretval: widestring): hresult; stdcall;
  function Move(aunit: int32; count: int32;
                                      out pretval: int32): hresult; stdcall;
  function MoveEndpointByUnit(endpoint: int32; aunit: int32; count: int32;
                                      out pretval: int32): hresult; stdcall;
  function MoveEndpointByRange(endpoint: int32;
                  const targetrange: imstextrange;
                                  targetendpoint: int32): hresult; stdcall;
  function Select(): hresult; stdcall;
  function AddToSelection(): hresult; stdcall;
  function RemoveFromSelection(): hresult; stdcall;
  function ScrollIntoView(aligntotop: int32): hresult; stdcall;
  function GetChildren(out pretval: pointer): hresult; stdcall;
 end;

 imsrangeinfo = interface(iunknown)         //private, for our own ranges
  ['{7C0E1C32-5B8A-4C1D-9F4B-1A2B3C4D5E6F}']
  function getstart(): int32;
  function getend(): int32;
 end;

{$interfaces corba}
 tmsaaserver = class;
 tmsaaitemkindty = (ik_widget,ik_cell,ik_header,ik_text,ik_menuitem,
                         ik_tab);

 tmsaaobject = class(tinterfacedobject,iaccessible,imsserviceprovider,
                                imsaccessibleex,imsrawprovider)
  private
   fuiaused: boolean;           //a client asked for the text pattern
   fserver: tmsaaserver;
   fwidget: twidget;            //the grid for cells and headers
   fid: int32;
   fkind: tmsaaitemkindty;
   frow,fcol: int32;            //cell, header: fcol, menu item, tab: frow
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
   function hastext(): boolean;                  //edit with text pattern
  public
   constructor create(const aserver: tmsaaserver; const awidget: twidget;
                                                         const aid: int32;
                  const akind: tmsaaitemkindty; const arow,acol: int32);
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
   //IServiceProvider
   function QueryService(const guidservice: tguid; const riid: tguid;
                                  out ppvobject: pointer): hresult; stdcall;
   //IAccessibleEx
   function GetObjectForChild(idchild: int32;
                             out pretval: imsaccessibleex): hresult; stdcall;
   function GetIAccessiblePair(out ppacc: iaccessible;
                                         out pidchild: int32): hresult; stdcall;
   function GetRuntimeId(out pretval: pointer): hresult; stdcall;
   function ConvertReturnedElement(const pin: imsrawprovider;
                             out ppretvalout: imsaccessibleex): hresult; stdcall;
   //IRawElementProviderSimple
   function get_ProviderOptions(out pretval: int32): hresult; stdcall;
   function GetPatternProvider(patternid: int32;
                                  out pretval: iunknown): hresult; stdcall;
   function GetPropertyValue(propertyid: int32;
                                  out pretval: tvariantarg): hresult; stdcall;
   function get_HostRawElementProvider(out pretval: pointer): hresult; stdcall;
   property widget: twidget read fwidget;
 end;

 tmsaatextprovider = class(tinterfacedobject,imstextprovider)
  private
   fobj: tmsaaobject;
   fref: iaccessible;                  //keeps the object alive
  public
   constructor create(const aobj: tmsaaobject);
   function GetSelection(out pretval: pointer): hresult; stdcall;
   function GetVisibleRanges(out pretval: pointer): hresult; stdcall;
   function RangeFromChild(const childelement: imsrawprovider;
                             out pretval: imstextrange): hresult; stdcall;
   function RangeFromPoint(point: tuiapoint;
                             out pretval: imstextrange): hresult; stdcall;
   function get_DocumentRange(out pretval: imstextrange): hresult; stdcall;
   function get_SupportedTextSelection(out pretval: int32): hresult; stdcall;
 end;

 tmsaatextrange = class(tinterfacedobject,imstextrange,imsrangeinfo)
  private
   fobj: tmsaaobject;
   fref: iaccessible;
   fa,fb: int32;                       //start, end (exclusive), 0 based
   function text(): msestring;
   procedure clip();
  public
   constructor create(const aobj: tmsaaobject; const a,b: int32);
   function getstart(): int32;
   function getend(): int32;
   function Clone(out pretval: imstextrange): hresult; stdcall;
   function Compare(const range: imstextrange;
                                      out pretval: int32): hresult; stdcall;
   function CompareEndpoints(endpoint: int32; const targetrange: imstextrange;
                    targetendpoint: int32; out pretval: int32): hresult; stdcall;
   function ExpandToEnclosingUnit(aunit: int32): hresult; stdcall;
   function FindAttribute(attributeid: int32; val: tvariantarg;
              backward: int32; out pretval: imstextrange): hresult; stdcall;
   function FindText(const atext: widestring; backward: int32;
              ignorecase: int32; out pretval: imstextrange): hresult; stdcall;
   function GetAttributeValue(attributeid: int32;
                                  out pretval: tvariantarg): hresult; stdcall;
   function GetBoundingRectangles(out pretval: pointer): hresult; stdcall;
   function GetEnclosingElement(out pretval: imsrawprovider): hresult; stdcall;
   function GetText(maxlength: int32; out pretval: widestring): hresult; stdcall;
   function Move(aunit: int32; count: int32;
                                      out pretval: int32): hresult; stdcall;
   function MoveEndpointByUnit(endpoint: int32; aunit: int32; count: int32;
                                      out pretval: int32): hresult; stdcall;
   function MoveEndpointByRange(endpoint: int32;
                  const targetrange: imstextrange;
                                  targetendpoint: int32): hresult; stdcall;
   function Select(): hresult; stdcall;
   function AddToSelection(): hresult; stdcall;
   function RemoveFromSelection(): hresult; stdcall;
   function ScrollIntoView(aligntotop: int32): hresult; stdcall;
   function GetChildren(out pretval: pointer): hresult; stdcall;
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
   function objectforitem(const awidget: twidget; const akind: tmsaaitemkindty;
                         const arow,acol: int32): tmsaaobject;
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
 tmenuitemcracker = class(tmenuitem);

 tmsaaautostarter = class
  private
   fdone: boolean;
   procedure doidle(var again: boolean);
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

function msaasafearraycreatevector(vt: word; lbound: int32;
                 celements: dword): pointer; stdcall; external 'oleaut32.dll'
                                                 name 'SafeArrayCreateVector';
function msaasafearrayputelement(psa: pointer; var index: int32;
                 pv: pointer): hresult; stdcall; external 'oleaut32.dll'
                                                 name 'SafeArrayPutElement';

type
 tuiaraiseproc = function(const provider: imsrawprovider;
                                     eventid: int32): hresult; stdcall;

const
 iid_iaccessible: tguid = '{618736E0-3C3D-11CF-810C-00AA00389B71}';
 iid_msaccessibleex: tguid = '{F8B80ADA-2C44-48D0-89BE-5FF23C9CD875}';
 iid_msrangeinfo: tguid = '{7C0E1C32-5B8A-4C1D-9F4B-1A2B3C4D5E6F}';

var
 uiaraiseproc: tuiaraiseproc;
 uiaresolved: boolean;

function sameguid(const a,b: tguid): boolean;
begin
 result:= comparemem(@a,@b,sizeof(tguid));
end;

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

//the text of a message box is painted by the message widget itself, it
//is published as a virtual static text child

function hasmessagetext(const w: twidget): boolean;
begin
 result:= (w <> nil) and (w.parentwidget = nil) and
         (asf_message in ac(w).getassistiveflags()) and
         (ac(w).getassistivetext() <> '');
end;

//slider and progress bar, both have a value between 0 and 1

function isvaluewidget(const w: twidget): boolean;
begin
 result:= (w <> nil) and ((w is tcustomslider) or (w is tcustomprogressbar));
end;

function widgetpercent(const w: twidget; out apercent: int32): boolean;
var
 r1: realty;
begin
 result:= false;
 apercent:= 0;
 r1:= emptyreal;
 if w is tcustomslider then begin
  r1:= tcustomslider(w).value;
 end
 else begin
  if w is tcustomprogressbar then begin
   r1:= tcustomprogressbar(w).value;
  end;
 end;
 if r1 <> emptyreal then begin
  apercent:= round(r1*100);                 //whole percent, no float noise
  result:= true;
 end;
end;

//menu helpers, same rules as in mseatspi

function ismenuwidget(const w: twidget): boolean;
begin
 result:= w is tpopupmenuwidget;
end;

function menuofwidget(const w: twidget): tmenuitem;
begin
 result:= nil;
 if w is tpopupmenuwidget then begin
  result:= tpopupmenuwidgetcracker(w).flayout.menu;
 end;
end;

function menuitemcount(const w: twidget): int32;
var
 m1: tmenuitem;
begin
 result:= 0;
 m1:= menuofwidget(w);
 if (m1 <> nil) and (tmenuitemcracker(m1).fsubmenu <> nil) then begin
  result:= tmenuitemcracker(m1).fsubmenu.count;
 end;
end;

function menuitemof(const w: twidget; const aindex: int32): tmenuitem;
var
 m1: tmenuitem;
begin
 result:= nil;
 m1:= menuofwidget(w);
 if (m1 <> nil) and (tmenuitemcracker(m1).fsubmenu <> nil) and
        (aindex >= 0) and (aindex < tmenuitemcracker(m1).fsubmenu.count) then begin
  result:= tmenuitemcracker(m1).fsubmenu[aindex];
 end;
end;

function menuitemhassubmenu(const aitem: tmenuitem): boolean;
begin
 result:= (tmenuitemcracker(aitem).fsubmenu <> nil) and
                                (tmenuitemcracker(aitem).fsubmenu.count > 0);
end;

function menuitemcaption(const aitem: tmenuitem): msestring;
var
 i1: int32;
begin
 result:= '';
 if aitem <> nil then begin
  result:= tmenuitemcracker(aitem).getiassistiveclient().
                                                    getassistiveselfcaption();
  for i1:= length(result) downto 1 do begin     //remove hotkey markers
   if result[i1] = '&' then begin
    delete(result,i1,1);
   end;
  end;
 end;
end;

function menuitemisseparator(const w: twidget; const aindex: int32): boolean;
var
 item1: tmenuitem;
begin
 item1:= menuitemof(w,aindex);
 result:= (item1 <> nil) and
               (mao_separator in tmenuitemcracker(item1).finfo.options);
end;

function menuitemstate(const w: twidget; const aindex: int32): card32;
var
 item1: tmenuitem;
 st: actionstatesty;
 opt1: menuactionoptionsty;
begin
 result:= state_invisible;
 item1:= menuitemof(w,aindex);
 if item1 = nil then begin
  exit;
 end;
 st:= tmenuitemcracker(item1).finfo.state;
 opt1:= tmenuitemcracker(item1).finfo.options;
 result:= 0;
 if as_disabled in st then begin
  result:= result or state_unavailable;
 end
 else begin
  result:= result or state_selectable or state_focusable;
 end;
 if (as_invisible in st) or not w.showing then begin
  result:= result or state_invisible;
 end;
 if (w is tpopupmenuwidget) and
                       (tpopupmenuwidget(w).activeitem = aindex) then begin
  result:= result or state_selected or state_focused;
 end;
 if (opt1 * [mao_checkbox,mao_radiobutton] <> []) and
                                                   (as_checked in st) then begin
  result:= result or state_checked;
 end;
 if menuitemhassubmenu(item1) then begin
  result:= result or state_haspopup;
 end;
end;

function menuitemactionname(const w: twidget; const aindex: int32): msestring;
var
 item1: tmenuitem;
begin
 result:= '';
 item1:= menuitemof(w,aindex);
 if (item1 <> nil) and item1.canactivate then begin
  if menuitemhassubmenu(item1) then begin
   result:= 'Open';
  end
  else begin
   result:= 'Execute';
  end;
 end;
end;

function menuitemdoaction(const w: twidget; const aindex: int32): boolean;
var
 item1: tmenuitem;
begin
 item1:= menuitemof(w,aindex);
 result:= (item1 <> nil) and item1.canactivate;
 if result then begin
  if menuitemhassubmenu(item1) then begin
   tpopupmenuwidget(w).activeitem:= aindex;         //opens the submenu
  end
  else begin
   item1.asyncexecute();
  end;
 end;
end;

function menuitemselect(const w: twidget; const aindex: int32): boolean;
var
 item1: tmenuitem;
begin
 item1:= menuitemof(w,aindex);
 result:= (item1 <> nil) and item1.canactivate;
 if result then begin
  tpopupmenuwidget(w).activeitem:= aindex;
 end;
end;

function menucellrect(const w: twidget; const aindex: int32): rectty;
begin                                                //widget relative
 result:= nullrect;
 if (w is tpopupmenuwidget) and (aindex >= 0) and
      (aindex < length(tpopupmenuwidgetcracker(w).flayout.cells)) then begin
  result:= tpopupmenuwidgetcracker(w).flayout.cells[aindex].dimouter;
 end;
end;

function menuitematpos(const w: twidget; const apos: pointty): int32;
var
 i1: int32;
begin
 result:= -1;
 if w is tpopupmenuwidget then begin
  for i1:= 0 to high(tpopupmenuwidgetcracker(w).flayout.cells) do begin
   if pointinrect(apos,menucellrect(w,i1)) then begin
    result:= i1;
    break;
   end;
  end;
 end;
end;

function findmenuwidget(const w: twidget;
                                const amenu: iassistiveclientmenu): twidget;
var
 i1: int32;
 m1: tmenuitem;
begin
 result:= nil;
 if w is tpopupmenuwidget then begin
  m1:= menuofwidget(w);
  if (m1 <> nil) and (pointer(tmenuitemcracker(m1).getiassistiveclient()) =
                                                         pointer(amenu)) then begin
   result:= w;
   exit;
  end;
 end;
 for i1:= 0 to w.widgetcount-1 do begin
  result:= findmenuwidget(w.widgets[i1],amenu);
  if result <> nil then begin
   exit;
  end;
 end;
end;

function menuwidgetfor(const amenu: iassistiveclientmenu): twidget;
var
 i1: int32;
 w: twidget;
begin
 result:= nil;
 for i1:= 0 to application.windowcount-1 do begin
  w:= application.windows[i1].owner;
  if w <> nil then begin
   result:= findmenuwidget(w,amenu);
   if result <> nil then begin
    exit;
   end;
  end;
 end;
end;

//tab bar helpers, same rules as in mseatspi

function tabcount(const w: twidget): int32;
begin
 result:= 0;
 if (w is tcustomtabbar) and (tcustomtabbar(w).tabs <> nil) then begin
  result:= tcustomtabbar(w).tabs.count;       //tabs is nil while destroyed
 end;
end;

function tabof(const w: twidget; const aindex: int32): ttab;
begin
 result:= nil;
 if (w is tcustomtabbar) and (tcustomtabbar(w).tabs <> nil) and
         (aindex >= 0) and (aindex < tcustomtabbar(w).tabs.count) then begin
  result:= tcustomtabbar(w).tabs[aindex];
 end;
end;

function tabcaption(const atab: ttab): msestring;
var
 i1: int32;
begin
 result:= '';
 if atab <> nil then begin
  result:= atab.caption;
  for i1:= length(result) downto 1 do begin    //remove hotkey markers
   if result[i1] = '&' then begin
    delete(result,i1,1);
   end;
  end;
 end;
end;

function tabenabled(const w: twidget; const aindex: int32): boolean;
var
 tab1: ttab;
begin
 tab1:= tabof(w,aindex);
 result:= (tab1 <> nil) and not (ts_disabled in tab1.state) and w.enabled;
end;

function tabstate(const w: twidget; const aindex: int32): card32;
var
 tab1: ttab;
begin
 result:= state_invisible;
 tab1:= tabof(w,aindex);
 if tab1 = nil then begin
  exit;
 end;
 result:= 0;
 if tabenabled(w,aindex) then begin
  result:= result or state_selectable or state_focusable;
 end
 else begin
  result:= result or state_unavailable;
 end;
 if (ts_invisible in tab1.state) or not w.showing then begin
  result:= result or state_invisible;
 end;
 if tcustomtabbar(w).activetab = aindex then begin
  result:= result or state_selected;
  if w.focused then begin
   result:= result or state_focused;
  end;
 end;
end;

function tabselect(const w: twidget; const aindex: int32): boolean;
begin
 result:= tabenabled(w,aindex);
 if result then begin
  tcustomtabbar(w).activetab:= aindex;
 end;
end;

function tabatpos(const w: twidget; const apos: pointty): int32;
var
 i1: int32;
begin
 result:= -1;
 for i1:= 0 to tabcount(w)-1 do begin
  if pointinrect(apos,tcustomtabbar(w).assistivetabrect(i1)) then begin
   result:= i1;
   break;
  end;
 end;
end;

//grid helpers, same rules as in mseatspi

function isgridwidget(const w: twidget): boolean;
         //string grid, draw grid: the cells are virtual objects,
         //the cells of widget grids are the widgets
begin
 result:= (w is tcustomgrid) and
                          not (asf_widgetgrid in ac(w).getassistiveflags());
end;

function gridrowcount(const w: twidget): int32;
begin
 result:= 0;
 if isgridwidget(w) then begin
  result:= tcustomgrid(w).rowcount;
 end;
end;

function gridcolcount(const w: twidget): int32;
begin
 result:= 0;
 if isgridwidget(w) then begin
  result:= tcustomgrid(w).datacols.count;
 end;
end;

function gridcellvalid(const w: twidget; const arow,acol: int32): boolean;
begin
 result:= isgridwidget(w) and (arow >= 0) and (acol >= 0) and
          (arow < tcustomgrid(w).rowcount) and
                                  (acol < tcustomgrid(w).datacols.count);
end;

function gridheadervalid(const w: twidget; const acol: int32): boolean;
begin
 result:= isgridwidget(w) and (acol >= 0) and
          (acol < tcustomgrid(w).datacols.count) and
          (tcustomgrid(w).fixrows.count > 0);
end;

function gridheadercount(const w: twidget): int32;
begin
 result:= 0;
 if isgridwidget(w) and (tcustomgrid(w).fixrows.count > 0) then begin
  result:= tcustomgrid(w).datacols.count;
 end;
end;

function gridcelltext(const w: twidget; const arow,acol: int32): msestring;
var
 gi: iassistiveclientgrid;
 fl: assistiveflagsty;
begin
 result:= '';
 if gridcellvalid(w,arow,acol) then begin
  gi:= tcustomgrid(w);
  result:= gi.getassistivecelltext(mgc(acol,arow),fl);
 end;
end;

function gridcolcaption(const w: twidget; const acol: int32): msestring;
var
 gi: iassistiveclientgrid;
begin
 result:= '';
 if isgridwidget(w) and (acol >= 0) and
                             (acol < tcustomgrid(w).datacols.count) then begin
  gi:= tcustomgrid(w);
  result:= gi.getassistivecellcaption(mgc(acol,-1));
 end;
end;

function gridfocusedcell(const w: twidget): gridcoordty;
var
 gi: iassistiveclientgrid;
begin
 result:= mgc(-1,-1);
 if isgridwidget(w) then begin
  gi:= tcustomgrid(w);
  result:= gi.getassistivefocusedcell();
 end;
end;

function gridcellrect(const w: twidget; const arow,acol: int32): rectty;
begin                                                //widget relative
 result:= nullrect;
 if gridcellvalid(w,arow,acol) then begin
  result:= tcustomgrid(w).cellrect(mgc(acol,arow));
  addpoint1(result.pos,w.clientpos);
 end;
end;

function gridheaderrect(const w: twidget; const acol: int32): rectty;
begin                                                //widget relative
 result:= nullrect;
 if gridheadervalid(w,acol) then begin
  result:= tcustomgrid(w).cellrect(mgc(acol,-1));
  addpoint1(result.pos,w.clientpos);
 end;
end;

//text helpers for the text pattern, offsets are 0 based

function texteditor(const w: twidget): tinplaceedit;
begin
 result:= nil;
 if (w <> nil) and (w is tcustomedit) then begin
  result:= tcustomedit(w).editor;
 end;
end;

function uiaisspace(const ch: msechar): boolean;
begin
 result:= (ch = ' ') or (ch = #9) or (ch = #10) or (ch = #13);
end;

function uiaunitstart(const s: msestring; const aunit,aoff: int32): int32;
         //start of the unit that contains aoff
var
 i1,len: int32;
begin
 len:= length(s);
 i1:= aoff;
 if i1 < 0 then begin
  i1:= 0;
 end;
 if i1 > len then begin
  i1:= len;
 end;
 case aunit of
  tu_character: begin
   result:= i1;
  end;
  tu_word,tu_line,tu_paragraph: begin
   if (i1 >= len) and (len > 0) then begin
    i1:= len-1;                      //caret at the end: the last unit
   end;
   if len = 0 then begin
    result:= 0;
   end
   else begin
    if aunit = tu_word then begin
     if uiaisspace(s[i1+1]) then begin
      while (i1 > 0) and uiaisspace(s[i1]) do begin
       dec(i1);
      end;
     end;
     while (i1 > 0) and not uiaisspace(s[i1]) do begin
      dec(i1);
     end;
    end
    else begin
     while (i1 > 0) and (s[i1] <> #10) do begin
      dec(i1);
     end;
    end;
    result:= i1;
   end;
  end;
  else begin
   result:= 0;                       //format, page, document
  end;
 end;
end;

function uiaunitnext(const s: msestring; const aunit,aoff: int32): int32;
         //start of the unit behind the unit that contains aoff
var
 i1,len: int32;
begin
 len:= length(s);
 if aoff >= len then begin
  result:= len;
  exit;
 end;
 case aunit of
  tu_character: begin
   result:= aoff + 1;
   if result < 0 then begin
    result:= 0;
   end;
  end;
  tu_word: begin
   i1:= uiaunitstart(s,aunit,aoff);
   while (i1 < len) and not uiaisspace(s[i1+1]) do begin
    inc(i1);
   end;
   while (i1 < len) and uiaisspace(s[i1+1]) do begin
    inc(i1);
   end;
   result:= i1;
  end;
  tu_line,tu_paragraph: begin
   i1:= uiaunitstart(s,aunit,aoff);
   while (i1 < len) and (s[i1+1] <> #10) do begin
    inc(i1);
   end;
   if i1 < len then begin
    inc(i1);                         //the line break belongs to the line
   end;
   result:= i1;
  end;
  else begin
   result:= len;
  end;
 end;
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
                                 const awidget: twidget; const aid: int32;
                  const akind: tmsaaitemkindty; const arow,acol: int32);
begin
 fserver:= aserver;
 fwidget:= awidget;
 fid:= aid;
 fkind:= akind;
 frow:= arow;
 fcol:= acol;
 inherited create();
end;

function tmsaaobject.defunct(): boolean;
begin
 result:= (fserver = nil) or (fwidget = nil);
end;

function tmsaaobject.isroot(): boolean;
begin
 //the form container also has asf_toplevel, it is a child of the form
 result:= (fwidget <> nil) and (fkind = ik_widget) and
                       (fwidget.parentwidget = nil) and
                       (asf_toplevel in ac(fwidget).getassistiveflags());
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
 if not defunct() and (fkind = ik_widget) then begin
  if ismenuwidget(fwidget) then begin       //the menu items
   result:= menuitemcount(fwidget);
  end
  else if fwidget is tcustomtabbar then begin   //the tabs
   result:= tabcount(fwidget);
  end
  else if isgridwidget(fwidget) then begin  //headers first, then the cells
   result:= gridheadercount(fwidget) +
                           gridrowcount(fwidget)*gridcolcount(fwidget);
  end
  else begin
   result:= fwidget.widgetcount;
   if hasmessagetext(fwidget) then begin
    inc(result);                            //the text comes first
   end;
  end;
 end;
end;

function tmsaaobject.childobject(const aindex: int32): tmsaaobject;
var
 hc,cc,i1: int32;
begin
 result:= nil;
 if defunct() or (fkind <> ik_widget) or (aindex < 0) then begin
  exit;
 end;
 if ismenuwidget(fwidget) then begin
  if aindex < menuitemcount(fwidget) then begin
   result:= fserver.objectforitem(fwidget,ik_menuitem,aindex,-1);
  end;
  exit;
 end;
 if fwidget is tcustomtabbar then begin
  if aindex < tabcount(fwidget) then begin
   result:= fserver.objectforitem(fwidget,ik_tab,aindex,-1);
  end;
  exit;
 end;
 if isgridwidget(fwidget) then begin
  hc:= gridheadercount(fwidget);
  cc:= gridcolcount(fwidget);
  if aindex < hc then begin
   result:= fserver.objectforitem(fwidget,ik_header,-1,aindex);
  end
  else begin
   i1:= aindex - hc;
   if (cc > 0) and (i1 div cc < gridrowcount(fwidget)) then begin
    result:= fserver.objectforitem(fwidget,ik_cell,i1 div cc,i1 mod cc);
   end;
  end;
 end
 else begin
  i1:= aindex;
  if hasmessagetext(fwidget) then begin
   if i1 = 0 then begin
    result:= fserver.objectforitem(fwidget,ik_text,-1,-1);
    exit;
   end;
   dec(i1);
  end;
  if i1 < fwidget.widgetcount then begin
   result:= fserver.objectforwidget(fwidget.widgets[i1]);
  end;
 end;
end;

function tmsaaobject.parentobject(): tmsaaobject;
begin
 result:= nil;
 if defunct() then begin
  exit;
 end;
 if fkind <> ik_widget then begin
  result:= fserver.objectforwidget(fwidget);             //the grid
 end
 else begin
  if not isroot() and (fwidget.parentwidget <> nil) then begin
   result:= fserver.objectforwidget(fwidget.parentwidget);
  end;
 end;
end;

function tmsaaobject.indexinparent(): int32;
var
 i1: int32;
 p: twidget;
begin
 result:= -1;
 if defunct() then begin
  exit;
 end;
 case fkind of
  ik_header: begin
   result:= fcol;
  end;
  ik_cell: begin
   result:= gridheadercount(fwidget) + frow*gridcolcount(fwidget) + fcol;
  end;
  ik_menuitem,ik_tab: begin
   result:= frow;
  end;
  ik_text: begin
   result:= 0;
  end;
  else begin
   if not isroot() then begin
    p:= fwidget.parentwidget;
    if p <> nil then begin
     for i1:= 0 to p.widgetcount-1 do begin
      if p.widgets[i1] = fwidget then begin
       result:= i1;
       if hasmessagetext(p) then begin
        inc(result);
       end;
       break;
      end;
     end;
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
 if defunct() then begin
  exit;
 end;
 if fkind = ik_cell then begin
  result:= gridcelltext(fwidget,frow,fcol);
  if gridheadervalid(fwidget,fcol) then begin
   //MSAA has no column header relation: the header is part of the name
   result:= gridcolcaption(fwidget,fcol)+': '+result;
  end;
  exit;
 end;
 if fkind = ik_header then begin
  result:= gridcolcaption(fwidget,fcol);
  exit;
 end;
 if fkind = ik_text then begin
  result:= ac(fwidget).getassistivetext();       //text of a message box
  exit;
 end;
 if fkind = ik_menuitem then begin
  result:= menuitemcaption(menuitemof(fwidget,frow));
  exit;
 end;
 if fkind = ik_tab then begin
  result:= tabcaption(tabof(fwidget,frow));
  exit;
 end;
 begin
  result:= widgetcaption(fwidget);
  if (result = '') and (isroot() or
          not (asf_toplevel in ac(fwidget).getassistiveflags())) then begin
   result:= ac(fwidget).getassistivename();    //not for the form container
  end;
  if (result = '') and isroot() and not ismenuwidget(fwidget) then begin
   result:= msestring(applicationname());
  end;
 end;
end;

function tmsaaobject.objvalue(): msestring;
var
 fl: assistiveflagsty;
 i1: int32;
begin
 result:= '';
 if not defunct() and (fkind = ik_widget) and isvaluewidget(fwidget) then begin
  if widgetpercent(fwidget,i1) then begin
   result:= msestring(inttostr(i1)+'%');
  end;
  exit;
 end;
 if not defunct() and (fkind = ik_widget) then begin
  fl:= ac(fwidget).getassistiveflags();
  if asf_textedit in fl then begin
   result:= ac(fwidget).getassistivetext();
  end;
 end;
end;

function tmsaaobject.objdescription(): msestring;
begin
 result:= '';
 if not defunct() and (fkind = ik_cell) then begin
  result:= gridcolcaption(fwidget,fcol);           //the column header
  exit;
 end;
 if not defunct() and (fkind = ik_widget) then begin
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
 if fkind = ik_cell then begin
  result:= role_cell;
  exit;
 end;
 if fkind = ik_header then begin
  result:= role_columnheader;
  exit;
 end;
 if fkind = ik_text then begin
  result:= role_statictext;
  exit;
 end;
 if fkind = ik_menuitem then begin
  if menuitemisseparator(fwidget,frow) then begin
   result:= role_separator;
  end
  else begin
   result:= role_menuitem;
  end;
  exit;
 end;
 if fkind = ik_tab then begin
  result:= role_pagetab;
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
 if w is tcustomslider then begin
  result:= role_slider;
  exit;
 end;
 if w is tcustomprogressbar then begin
  result:= role_progressbar;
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
 if isroot() then begin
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
 c1: gridcoordty;
begin
 result:= 0;
 if defunct() then begin
  exit;
 end;
 if fkind <> ik_widget then begin
  if fkind = ik_menuitem then begin
   result:= menuitemstate(fwidget,frow);
   exit;
  end;
  if fkind = ik_tab then begin
   result:= tabstate(fwidget,frow);
   exit;
  end;
  if fkind = ik_cell then begin
   result:= state_selectable or state_focusable;
   if not gridcellvalid(fwidget,frow,fcol) then begin
    result:= result or state_invisible;
   end
   else begin
    if not (fwidget.showing and
         tcustomgrid(fwidget).cellvisible(mgc(fcol,frow))) then begin
     result:= result or state_offscreen;
    end;
    c1:= gridfocusedcell(fwidget);
    if (c1.row = frow) and (c1.col = fcol) then begin
     result:= result or state_selected;
     if fwidget.focused then begin
      result:= result or state_focused;
     end;
    end;
   end;
  end
  else begin
   if not fwidget.showing then begin
    result:= result or state_invisible;
   end;
  end;
  exit;
 end;
 fl:= ac(fwidget).getassistiveflags();
 if asf_disabled in fl then begin
  result:= result or state_unavailable;
 end;
 if fwidget.canfocus() and not (fwidget is tcustomprogressbar) then begin
  result:= result or state_focusable;       //a progress bar is only displayed
 end;
 if fwidget is tcustomprogressbar then begin
  result:= result or state_readonly;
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
  case fkind of
   ik_cell: begin
    result:= gridcellrect(fwidget,frow,fcol);
    addpoint1(result.pos,fwidget.widgetscreenrect.pos);
   end;
   ik_header: begin
    result:= gridheaderrect(fwidget,fcol);
    addpoint1(result.pos,fwidget.widgetscreenrect.pos);
   end;
   ik_menuitem: begin
    result:= menucellrect(fwidget,frow);
    addpoint1(result.pos,fwidget.widgetscreenrect.pos);
   end;
   ik_tab: begin
    result:= tcustomtabbar(fwidget).assistivetabrect(frow);
    addpoint1(result.pos,fwidget.widgetscreenrect.pos);
   end;
   else begin
    result:= fwidget.widgetscreenrect;
   end;
  end;
  result:= windevrect(result);
 end;
end;

function tmsaaobject.objdefaultaction(): msestring;
begin
 result:= '';
 if not defunct() and (fkind = ik_menuitem) then begin
  result:= menuitemactionname(fwidget,frow);
  exit;
 end;
 if not defunct() and (fkind = ik_tab) then begin
  if tabenabled(fwidget,frow) then begin
   result:= 'Switch';
  end;
  exit;
 end;
 if not defunct() and (fkind = ik_widget) and widgethasaction(fwidget) then begin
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
  dbg('get_accState id '+inttostr(o1.fid)+' '+inttohex(o1.objstate(),8));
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
 c1: gridcoordty;
 w,w1: twidget;
 o1: tmsaaobject;
 i1: int32;
begin
 dbg('get_accFocus id '+inttostr(fid));
 clearvariant(pvarchild);
 result:= hr_false;
 if defunct() then begin
  result:= hr_fail;
  exit;
 end;
 if fkind <> ik_widget then begin               //cells have no children
  exit;
 end;
 if ismenuwidget(fwidget) then begin              //the active menu item
  i1:= tpopupmenuwidget(fwidget).activeitem;
  if (i1 >= 0) and (i1 < menuitemcount(fwidget)) then begin
   setvarobject(pvarchild,fserver.objectforitem(fwidget,ik_menuitem,i1,-1));
   result:= hr_ok;
  end;
  exit;
 end;
 w:= nil;
 if fwidget.window <> nil then begin
  w:= fwidget.window.focusedwidget;
 end;
 if w = fwidget then begin
  if fwidget is tcustomtabbar then begin        //the active tab
   i1:= tcustomtabbar(fwidget).activetab;
   if (i1 >= 0) and (i1 < tabcount(fwidget)) then begin
    setvarobject(pvarchild,fserver.objectforitem(fwidget,ik_tab,i1,-1));
    result:= hr_ok;
    exit;
   end;
  end;
  if isgridwidget(fwidget) then begin           //the focused cell
   c1:= gridfocusedcell(fwidget);
   if gridcellvalid(fwidget,c1.row,c1.col) then begin
    setvarobject(pvarchild,fserver.objectforitem(fwidget,ik_cell,c1.row,c1.col));
    result:= hr_ok;
    exit;
   end;
  end;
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
  if o1.fkind = ik_menuitem then begin
   if (flagsselect and (selflag_takefocus or selflag_takeselection) <> 0) and
              menuitemselect(o1.fwidget,o1.frow) then begin
    result:= hr_ok;
   end;
   exit;
  end;
  if o1.fkind = ik_tab then begin
   if (flagsselect and (selflag_takefocus or selflag_takeselection) <> 0) and
              tabselect(o1.fwidget,o1.frow) then begin
    result:= hr_ok;
   end;
   exit;
  end;
  if (flagsselect and selflag_takefocus <> 0) and o1.fwidget.canfocus() then begin
   o1.fwidget.setfocus();
   if (o1.fkind = ik_cell) and gridcellvalid(o1.fwidget,o1.frow,o1.fcol) then begin
    with tcustomgrid(o1.fwidget) do begin
     col:= o1.fcol;
     row:= o1.frow;
    end;
   end;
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
 i1: int32;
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
  if ismenuwidget(fwidget) then begin
   i1:= menuitematpos(fwidget,subpoint(pt1,rect1.pos));
   if i1 >= 0 then begin
    setvarobject(pvarchild,fserver.objectforitem(fwidget,ik_menuitem,i1,-1));
    result:= hr_ok;
    exit;
   end;
  end;
  if fwidget is tcustomtabbar then begin
   i1:= tabatpos(fwidget,subpoint(pt1,rect1.pos));
   if i1 >= 0 then begin
    setvarobject(pvarchild,fserver.objectforitem(fwidget,ik_tab,i1,-1));
    result:= hr_ok;
    exit;
   end;
  end;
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
  if o1.fkind = ik_menuitem then begin
   if not menuitemdoaction(o1.fwidget,o1.frow) then begin
    result:= hr_false;
   end;
  end
  else if o1.fkind = ik_tab then begin
   if not tabselect(o1.fwidget,o1.frow) then begin
    result:= hr_false;
   end;
  end
  else begin
   if (o1.fkind = ik_widget) and widgethasaction(o1.fwidget) then begin
    widgetdoaction(o1.fwidget);
   end
   else begin
    result:= hr_false;
   end;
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
var
 o1: tmsaaobject;
 s1: string;
 i1,i2: int32;
begin
 result:= resolve(varchild,o1);
 if result = hr_ok then begin
  result:= hr_notimpl;
  if (o1.fkind = ik_widget) and (o1.fwidget is tcustomslider) and
                                              o1.fwidget.enabled then begin
   s1:= trim(string(szvalue));
   if (s1 <> '') and (s1[length(s1)] = '%') then begin
    setlength(s1,length(s1)-1);
   end;
   val(s1,i1,i2);
   if i2 = 0 then begin                     //percent
    if i1 < 0 then begin
     i1:= 0;
    end;
    if i1 > 100 then begin
     i1:= 100;
    end;
    tcustomslider(o1.fwidget).value:= i1/100;
    result:= hr_ok;
   end
   else begin
    result:= hr_invalidarg;
   end;
  end;
 end;
end;

function tmsaaobject.hastext(): boolean;
begin
 result:= msaauia and not defunct() and (fkind = ik_widget) and
          (asf_textedit in ac(fwidget).getassistiveflags()) and
                                              (texteditor(fwidget) <> nil);
end;

//IServiceProvider, IAccessibleEx and IRawElementProviderSimple

function tmsaaobject.QueryService(const guidservice: tguid;
                  const riid: tguid; out ppvobject: pointer): hresult; stdcall;
begin
 ppvobject:= nil;
 result:= hr_nointerface;
 if hastext() and sameguid(guidservice,iid_msaccessibleex) then begin
  if queryinterface(riid,ppvobject) = 0 then begin
   fuiaused:= true;
   result:= hr_ok;
  end
  else begin
   ppvobject:= nil;
  end;
 end;
end;

function tmsaaobject.GetObjectForChild(idchild: int32;
                             out pretval: imsaccessibleex): hresult; stdcall;
begin
 pretval:= nil;                        //no child has its own object
 result:= hr_ok;
end;

function tmsaaobject.GetIAccessiblePair(out ppacc: iaccessible;
                                         out pidchild: int32): hresult; stdcall;
begin
 ppacc:= self;
 pidchild:= 0;                         //self
 result:= hr_ok;
end;

function tmsaaobject.GetRuntimeId(out pretval: pointer): hresult; stdcall;
begin
 pretval:= nil;                        //UI Automation makes an id
 result:= hr_ok;
end;

function tmsaaobject.ConvertReturnedElement(const pin: imsrawprovider;
                             out ppretvalout: imsaccessibleex): hresult; stdcall;
begin
 ppretvalout:= nil;
 result:= hr_invalidarg;
 if (pin <> nil) and (pin.queryinterface(iid_msaccessibleex,
                                                     ppretvalout) = 0) then begin
  result:= hr_ok;
 end;
end;

function tmsaaobject.get_ProviderOptions(out pretval: int32): hresult; stdcall;
begin
 pretval:= 1;                          //ProviderOptions_ServerSideProvider
 result:= hr_ok;
end;

function tmsaaobject.GetPatternProvider(patternid: int32;
                                  out pretval: iunknown): hresult; stdcall;
var
 tp: imstextprovider;
begin
 pretval:= nil;
 result:= hr_ok;
 if (patternid = uia_textpatternid) and hastext() then begin
  dbg('GetPatternProvider text id '+inttostr(fid));
  fuiaused:= true;
  tp:= tmsaatextprovider.create(self);
  pretval:= tp;
 end;
end;

function tmsaaobject.GetPropertyValue(propertyid: int32;
                                  out pretval: tvariantarg): hresult; stdcall;
begin
 clearvariant(pretval);                //empty: not supported here
 result:= hr_ok;
 if hastext() then begin
  case propertyid of
   uia_istextpatternavailableid: begin
    pretval.vt:= vt_bool;
    pretval.data[0]:= $ffff;           //VARIANT_TRUE
   end;
   uia_controltypepropertyid: begin
    setvarint(pretval,uia_editcontroltypeid);
   end;
  end;
 end;
end;

function tmsaaobject.get_HostRawElementProvider(out pretval: pointer): hresult;
                                                                      stdcall;
begin
 pretval:= nil;
 result:= hr_ok;
end;

//text provider

constructor tmsaatextprovider.create(const aobj: tmsaaobject);
begin
 fobj:= aobj;
 fref:= aobj;
 inherited create();
end;

function newrangearray(const aobj: tmsaaobject; const a,b: int32): pointer;
var
 psa: pointer;
 r: imstextrange;
 u: iunknown;
 i1: int32;
begin
 psa:= msaasafearraycreatevector(vt_unknown,0,1);
 if psa <> nil then begin
  r:= tmsaatextrange.create(aobj,a,b);
  u:= r;
  i1:= 0;
  msaasafearrayputelement(psa,i1,pointer(u));      //adds a reference
 end;
 result:= psa;
end;

function tmsaatextprovider.GetSelection(out pretval: pointer): hresult;
                                                                      stdcall;
var
 ed: tinplaceedit;
 i1,i2: int32;
begin
 pretval:= nil;
 result:= hr_fail;
 if not fobj.defunct() then begin
  i1:= ac(fobj.fwidget).getassistivecaretindex();
  if i1 < 0 then begin
   i1:= 0;
  end;
  i2:= i1;
  ed:= texteditor(fobj.fwidget);
  if (ed <> nil) and (ed.sellength > 0) then begin
   i1:= ed.selstart;
   i2:= i1 + ed.sellength;
  end;
  pretval:= newrangearray(fobj,i1,i2);
  dbg('text GetSelection '+inttostr(i1)+' '+inttostr(i2));
  if pretval <> nil then begin
   result:= hr_ok;
  end;
 end;
end;

function tmsaatextprovider.GetVisibleRanges(out pretval: pointer): hresult;
                                                                      stdcall;
begin
 pretval:= nil;
 result:= hr_fail;
 if not fobj.defunct() then begin
  pretval:= newrangearray(fobj,0,length(ac(fobj.fwidget).getassistivetext()));
  if pretval <> nil then begin
   result:= hr_ok;
  end;
 end;
end;

function tmsaatextprovider.RangeFromChild(const childelement: imsrawprovider;
                             out pretval: imstextrange): hresult; stdcall;
begin
 pretval:= nil;
 result:= hr_notimpl;                  //no embedded objects
end;

function tmsaatextprovider.RangeFromPoint(point: tuiapoint;
                             out pretval: imstextrange): hresult; stdcall;
begin
 pretval:= nil;
 result:= hr_notimpl;
end;

function tmsaatextprovider.get_DocumentRange(out pretval: imstextrange): hresult;
                                                                      stdcall;
begin
 pretval:= nil;
 result:= hr_fail;
 if not fobj.defunct() then begin
  pretval:= tmsaatextrange.create(fobj,0,
                          length(ac(fobj.fwidget).getassistivetext()));
  result:= hr_ok;
 end;
end;

function tmsaatextprovider.get_SupportedTextSelection(out pretval: int32): hresult;
                                                                      stdcall;
begin
 pretval:= 1;                          //SupportedTextSelection_Single
 result:= hr_ok;
end;

//text range

constructor tmsaatextrange.create(const aobj: tmsaaobject; const a,b: int32);
begin
 fobj:= aobj;
 fref:= aobj;
 fa:= a;
 fb:= b;
 inherited create();
 clip();
end;

function tmsaatextrange.text(): msestring;
begin
 result:= '';
 if not fobj.defunct() then begin
  result:= ac(fobj.fwidget).getassistivetext();
 end;
end;

procedure tmsaatextrange.clip();
var
 len: int32;
begin
 len:= length(text());
 if fa < 0 then begin
  fa:= 0;
 end;
 if fa > len then begin
  fa:= len;
 end;
 if fb > len then begin
  fb:= len;
 end;
 if fb < fa then begin
  fb:= fa;
 end;
end;

function tmsaatextrange.getstart(): int32;
begin
 result:= fa;
end;

function tmsaatextrange.getend(): int32;
begin
 result:= fb;
end;

function peerrange(const r: imstextrange; out a,b: int32): boolean;
var
 ri: imsrangeinfo;
begin
 a:= 0;
 b:= 0;
 result:= (r <> nil) and (r.queryinterface(iid_msrangeinfo,ri) = 0);
 if result then begin
  a:= ri.getstart();
  b:= ri.getend();
 end;
end;

function tmsaatextrange.Clone(out pretval: imstextrange): hresult; stdcall;
begin
 pretval:= tmsaatextrange.create(fobj,fa,fb);
 result:= hr_ok;
end;

function tmsaatextrange.Compare(const range: imstextrange;
                                      out pretval: int32): hresult; stdcall;
var
 a,b: int32;
begin
 pretval:= 0;
 result:= hr_ok;
 if peerrange(range,a,b) and (a = fa) and (b = fb) then begin
  pretval:= 1;
 end;
end;

function tmsaatextrange.CompareEndpoints(endpoint: int32;
          const targetrange: imstextrange; targetendpoint: int32;
                                      out pretval: int32): hresult; stdcall;
var
 a,b,i1,i2: int32;
begin
 pretval:= 0;
 result:= hr_invalidarg;
 if peerrange(targetrange,a,b) then begin
  if endpoint = 0 then begin
   i1:= fa;
  end
  else begin
   i1:= fb;
  end;
  if targetendpoint = 0 then begin
   i2:= a;
  end
  else begin
   i2:= b;
  end;
  pretval:= i1 - i2;
  result:= hr_ok;
 end;
end;

function tmsaatextrange.ExpandToEnclosingUnit(aunit: int32): hresult; stdcall;
var
 s1: msestring;
begin
 s1:= text();
 fa:= uiaunitstart(s1,aunit,fa);
 fb:= uiaunitnext(s1,aunit,fa);
 if (aunit = tu_character) and (fa >= length(s1)) then begin
  fb:= fa;                             //empty range at the end
 end;
 result:= hr_ok;
end;

function tmsaatextrange.FindAttribute(attributeid: int32; val: tvariantarg;
              backward: int32; out pretval: imstextrange): hresult; stdcall;
begin
 pretval:= nil;
 result:= hr_ok;                       //no attributes, nothing found
end;

function tmsaatextrange.FindText(const atext: widestring; backward: int32;
              ignorecase: int32; out pretval: imstextrange): hresult; stdcall;
var
 s1,s2: msestring;
 i1,i2,start1: int32;
begin
 pretval:= nil;
 result:= hr_ok;
 s1:= copy(text(),fa+1,fb-fa);
 s2:= msestring(atext);
 if ignorecase <> 0 then begin
  s1:= mseuppercase(s1);
  s2:= mseuppercase(s2);
 end;
 if s2 <> '' then begin
  i1:= 0;                              //1 based position, 0: not found
  start1:= 1;
  while start1 <= length(s1) do begin
   i2:= pos(s2,copy(s1,start1,maxint));
   if i2 = 0 then begin
    break;
   end;
   i1:= start1 + i2 - 1;
   if backward = 0 then begin
    break;                             //the first match
   end;
   start1:= i1 + 1;                    //the last match
  end;
  if i1 > 0 then begin
   pretval:= tmsaatextrange.create(fobj,fa+i1-1,fa+i1-1+length(s2));
  end;
 end;
end;

function tmsaatextrange.GetAttributeValue(attributeid: int32;
                                  out pretval: tvariantarg): hresult; stdcall;
begin
 clearvariant(pretval);
 result:= hr_ok;
end;

function tmsaatextrange.GetBoundingRectangles(out pretval: pointer): hresult;
                                                                      stdcall;
var
 psa: pointer;
 rect1: rectty;
 d1: double;
 i1,i2: int32;
begin
 pretval:= nil;
 result:= hr_fail;
 if not fobj.defunct() then begin
  rect1:= fobj.objscreenrect();         //the whole edit
  psa:= msaasafearraycreatevector(vt_r8,0,4);
  if psa <> nil then begin
   for i1:= 0 to 3 do begin
    case i1 of
     0: d1:= rect1.x;
     1: d1:= rect1.y;
     2: d1:= rect1.cx;
     else d1:= rect1.cy;
    end;
    i2:= i1;
    msaasafearrayputelement(psa,i2,@d1);
   end;
   pretval:= psa;
   result:= hr_ok;
  end;
 end;
end;

function tmsaatextrange.GetEnclosingElement(out pretval: imsrawprovider): hresult;
                                                                      stdcall;
begin
 pretval:= fobj;
 result:= hr_ok;
end;

function tmsaatextrange.GetText(maxlength: int32;
                                      out pretval: widestring): hresult; stdcall;
var
 s1: msestring;
begin
 s1:= copy(text(),fa+1,fb-fa);
 if (maxlength >= 0) and (length(s1) > maxlength) then begin
  setlength(s1,maxlength);
 end;
 pretval:= s1;
 dbg('range GetText '+inttostr(fa)+' '+inttostr(fb)+' '+string(s1));
 result:= hr_ok;
end;

function tmsaatextrange.Move(aunit: int32; count: int32;
                                      out pretval: int32): hresult; stdcall;
var
 s1: msestring;
 i1,len: int32;
begin
 s1:= text();
 len:= length(s1);
 pretval:= 0;
 fa:= uiaunitstart(s1,aunit,fa);
 if count > 0 then begin
  while (pretval < count) and (fa < len) do begin
   fa:= uiaunitnext(s1,aunit,fa);
   inc(pretval);
  end;
 end
 else begin
  while (pretval > count) and (fa > 0) do begin
   fa:= uiaunitstart(s1,aunit,fa-1);
   dec(pretval);
  end;
 end;
 fb:= uiaunitnext(s1,aunit,fa);
 if (aunit = tu_character) and (fa >= len) then begin
  fb:= fa;
 end;
 result:= hr_ok;
end;

function tmsaatextrange.MoveEndpointByUnit(endpoint: int32; aunit: int32;
                           count: int32; out pretval: int32): hresult; stdcall;
var
 s1: msestring;
 pos1,len: int32;
begin
 s1:= text();
 len:= length(s1);
 pretval:= 0;
 if endpoint = 0 then begin
  pos1:= fa;
 end
 else begin
  pos1:= fb;
 end;
 if count > 0 then begin
  while (pretval < count) and (pos1 < len) do begin
   pos1:= uiaunitnext(s1,aunit,pos1);
   inc(pretval);
  end;
 end
 else begin
  while (pretval > count) and (pos1 > 0) do begin
   pos1:= uiaunitstart(s1,aunit,pos1-1);
   dec(pretval);
  end;
 end;
 if endpoint = 0 then begin
  fa:= pos1;
  if fb < fa then begin
   fb:= fa;
  end;
 end
 else begin
  fb:= pos1;
  if fa > fb then begin
   fa:= fb;
  end;
 end;
 result:= hr_ok;
end;

function tmsaatextrange.MoveEndpointByRange(endpoint: int32;
        const targetrange: imstextrange; targetendpoint: int32): hresult;
                                                                      stdcall;
var
 a,b,i1: int32;
begin
 result:= hr_invalidarg;
 if peerrange(targetrange,a,b) then begin
  if targetendpoint = 0 then begin
   i1:= a;
  end
  else begin
   i1:= b;
  end;
  if endpoint = 0 then begin
   fa:= i1;
   if fb < fa then begin
    fb:= fa;
   end;
  end
  else begin
   fb:= i1;
   if fa > fb then begin
    fa:= fb;
   end;
  end;
  clip();
  result:= hr_ok;
 end;
end;

function tmsaatextrange.Select(): hresult; stdcall;
var
 ed: tinplaceedit;
begin
 result:= hr_fail;
 if not fobj.defunct() then begin
  ed:= texteditor(fobj.fwidget);
  if ed <> nil then begin
   if fb > fa then begin
    ed.selstart:= fa;
    ed.sellength:= fb-fa;
   end
   else begin
    ed.curindex:= fa;
   end;
   result:= hr_ok;
  end;
 end;
end;

function tmsaatextrange.AddToSelection(): hresult; stdcall;
begin
 result:= hr_notimpl;                  //single selection only
end;

function tmsaatextrange.RemoveFromSelection(): hresult; stdcall;
begin
 result:= hr_notimpl;
end;

function tmsaatextrange.ScrollIntoView(aligntotop: int32): hresult; stdcall;
begin
 result:= hr_ok;
end;

function tmsaatextrange.GetChildren(out pretval: pointer): hresult; stdcall;
begin
 pretval:= msaasafearraycreatevector(vt_unknown,0,0);
 if pretval <> nil then begin
  result:= hr_ok;
 end
 else begin
  result:= hr_fail;
 end;
end;

procedure uiaraise(const aobj: tmsaaobject; const aeventid: int32);
var
 h1: thandle;
 rp: imsrawprovider;
 hr1: hresult;
begin
 if (aobj <> nil) and aobj.fuiaused and not aobj.defunct() then begin
  if not uiaresolved then begin
   uiaresolved:= true;
   h1:= loadlibrary('uiautomationcore.dll');
   if h1 <> 0 then begin
    uiaraiseproc:= tuiaraiseproc(getprocaddress(h1,'UiaRaiseAutomationEvent'));
   end;
  end;
  if assigned(uiaraiseproc) then begin
   rp:= aobj;
   hr1:= uiaraiseproc(rp,aeventid);
   dbg('uia event '+inttostr(aeventid)+' id '+inttostr(aobj.fid)+
                                          ' result '+inttohex(card32(hr1),8));
  end;
 end;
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
  if applicationallocated() and not applicationdestroyed() then begin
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
begin
 result:= objectforitem(awidget,ik_widget,-1,-1);
end;

function tmsaaserver.objectforitem(const awidget: twidget;
                    const akind: tmsaaitemkindty;
                    const arow,acol: int32): tmsaaobject;
var
 i1: int32;
begin
 result:= nil;
 if (awidget <> nil) and fstarted then begin
  for i1:= 0 to high(fobjs) do begin
   with fobjs[i1] do begin
    if (fwidget = awidget) and (fkind = akind) and (frow = arow) and
                                                   (fcol = acol) then begin
     result:= fobjs[i1];
     exit;
    end;
   end;
  end;
  result:= tmsaaobject.create(self,awidget,fnextid,akind,arow,acol);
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
 w1,w2: twidget;
begin
 //Windows itself sends the foreground event for the window. An alert event
 //on the alert object makes the reader read the whole window, so the alert
 //event is sent for the message text object only.
 if (sender <> nil) and (sender.getassistivewidget() <> nil) then begin
  w2:= twidget(sender.getassistivewidget());
  if w2.showing and hasmessagetext(w2) then begin
   notify(event_system_alert,objectforitem(w2,ik_text,-1,-1));
  end
  else begin
   w1:= w2.window.focusedwidget;
   if w1 <> nil then begin              //announce the focused widget again
    notify(event_object_focus,objectforwidget(w1));
   end;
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
var
 w1: twidget;
 c1: gridcoordty;
begin
 dbg('dofocuschanged');
 if (newwidget <> nil) and (newwidget.getassistivewidget() <> nil) then begin
  w1:= twidget(newwidget.getassistivewidget());
  notify(event_object_focus,objectforwidget(w1));
  if (w1 is tcustomtabbar) and (tcustomtabbar(w1).activetab >= 0) and
              (tcustomtabbar(w1).activetab < tabcount(w1)) then begin
   notify(event_object_focus,                      //the active tab last
        objectforitem(w1,ik_tab,tcustomtabbar(w1).activetab,-1));
  end;
  if isgridwidget(w1) then begin
   c1:= gridfocusedcell(w1);
   if gridcellvalid(w1,c1.row,c1.col) then begin     //the cell last
    notify(event_object_focus,objectforitem(w1,ik_cell,c1.row,c1.col));
   end;
  end;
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
  end
  else begin
   if isvaluewidget(w1) then begin             //slider, progress bar
    notify(event_object_valuechange,objectforwidget(w1));
   end;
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
var
 w1: twidget;
 o1: tmsaaobject;
begin
 if (sender <> nil) and (info.eventkind = cek_focusedcellchanged) and
                                (sender.getassistivewidget() <> nil) then begin
  w1:= twidget(sender.getassistivewidget());
  if gridcellvalid(w1,info.newcell.row,info.newcell.col) then begin
   o1:= objectforitem(w1,ik_cell,info.newcell.row,info.newcell.col);
   notify(event_object_selection,o1);
   if w1.focused then begin
    notify(event_object_focus,o1);
   end;
  end;
 end;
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
 if (sender <> nil) and (sender.getassistivewidget() <> nil) then begin
  uiaraise(objectforwidget(twidget(sender.getassistivewidget())),
                                          uia_text_textchangedevent);
 end;
 if fnext <> nil then begin
  fnext.doeditcharenter(sender,achar);
 end;
end;

procedure tmsaaserver.doeditchardelete(const sender: iassistiveclientedit;
                                                const achar: msestring);
begin
 if (sender <> nil) and (sender.getassistivewidget() <> nil) then begin
  uiaraise(objectforwidget(twidget(sender.getassistivewidget())),
                                          uia_text_textchangedevent);
 end;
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
var
 o1: tmsaaobject;
begin
 if (sender <> nil) and (sender.getassistivewidget() <> nil) then begin
  o1:= objectforwidget(twidget(sender.getassistivewidget()));
  if (o1 <> nil) and o1.fuiaused then begin
   uiaraise(o1,uia_text_textselectionchangedevent);
  end;
  notify(event_object_textselectionchanged,o1);      //MSAA event too
 end;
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
 if (sender <> nil) and (sender.getassistivewidget() <> nil) then begin
  uiaraise(objectforwidget(twidget(sender.getassistivewidget())),
                                          uia_text_textchangedevent);
 end;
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
var
 w: twidget;
 o1: tmsaaobject;
begin
 if (sender <> nil) and (aindex >= 0) and
                                (sender.getassistivewidget() <> nil) then begin
  w:= twidget(sender.getassistivewidget());
  //tab bars: ignore mouse hovering over inactive tabs
  if (w is tcustomtabbar) and (tcustomtabbar(w).activetab = aindex) and
                                            (aindex < tabcount(w)) then begin
   dbg('doitementer tab '+inttostr(aindex));
   o1:= objectforitem(w,ik_tab,aindex,-1);
   notify(event_object_selection,o1);
   if w.focused then begin
    notify(event_object_focus,o1);
   end;
  end;
 end;
 if fnext <> nil then begin
  fnext.doitementer(sender,items,aindex);
 end;
end;

procedure tmsaaserver.domenuactivated(const sender: iassistiveclientmenu);
var
 w: twidget;
begin
 dbg('domenuactivated');
 w:= menuwidgetfor(sender);
 if w <> nil then begin
  if mlo_main in tpopupmenuwidgetcracker(w).flayout.options then begin
   notify(event_system_menustart,objectforwidget(w));
  end
  else begin
   notify(event_system_menupopupstart,objectforwidget(w));
  end;
 end;
 if fnext <> nil then begin
  fnext.domenuactivated(sender);
 end;
end;

procedure tmsaaserver.doitementer(const sender: iassistiveclientmenu;
                         const items: menucellinfoarty; const aindex: integer);
var
 w: twidget;
begin
 dbg('doitementer menu '+inttostr(aindex));
 if (sender <> nil) and (aindex >= 0) then begin
  w:= menuwidgetfor(sender);
  if (w <> nil) and (aindex < menuitemcount(w)) then begin
   notify(event_object_focus,objectforitem(w,ik_menuitem,aindex,-1));
  end;
 end;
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
//Starts MSAA from the idle handler: the application is initialized by then.
//(a timer created in the unit initialization crashes on Windows, its mutex
//does not exist before application.initialize)

constructor tmsaaautostarter.create();
begin
 application.registeronidle(@doidle);
end;

destructor tmsaaautostarter.destroy();
begin
 if applicationallocated() and not applicationdestroyed() then begin
  application.unregisteronidle(@doidle);
 end;
 inherited;
end;

procedure tmsaaautostarter.doidle(var again: boolean);
begin
 if not fdone then begin
  fdone:= true;
  if not msaaenable() then begin
   writeln(stderr,'MSAA: '+msaalasterror());
  end;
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
 if getenvironmentvariable('MSEMSAAUIA') = '0' then begin
  msaauia:= false;
 end;
 if getenvironmentvariable('MSEMSAA') <> '0' then begin
  autostarter:= tmsaaautostarter.create();
 end;
finalization
 freeandnil(autostarter);
 server.free();
end.
