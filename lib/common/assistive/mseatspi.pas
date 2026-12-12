{ MSEgui Copyright (c) 2026 by Martin Schreiber

    See the file COPYING.MSE, included in this distribution,
    for details about the copyright.

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
}
{ AT-SPI2 bridge: publishes the MSEgui widgets on the accessibility bus so
  that screen readers like Orca can read them. Works with X11 and Wayland,
  it only needs libdbus.

  atspienable() must be called when the application is running (for example
  from a timer). It
   - connects to the accessibility bus,
   - serves the application root and the widgets on demand,
   - announces the application to the AT-SPI registry,
   - installs itself as assistiveserver (a previously installed server, for
     example a tassistivehandler, keeps getting all events).

  Step 2: Accessible, Component, Text (read only), Application, events for
  focus, window activation and caret movement.
  Step 3: typing echo, check boxes, radio buttons, Action (buttons),
  menu bars, popup menus and menu items (virtual objects without widget). }
unit mseatspi;
{$ifdef FPC}{$mode objfpc}{$h+}{$interfaces corba}{$endif}
{$R-}{$Q-}
interface
uses
 msetypes,msestrings;

function atspienable(): boolean;     //true if ok
procedure atspidisable();
function atspienabled(): boolean;
function atspilasterror(): string;

var
 atspidebug: boolean = false;      //writeln of events and requests

implementation
uses
 classes,mclasses,sysutils,msectypes,msedbus,msedbusinterface,mseassistiveserver,
 mseassistiveclient,msegui,mseguiglob,mseglob,msegraphutils,mseact,mseshapes,
 msemenus,msemenuwidgets,msegrids,msesimplewidgets,msegraphedits,msetabs,
 mseeditglob,msegridsglob,msetimer,mseedit,mseinplaceedit,msereal;

const
 atspiregistry = 'org.a11y.atspi.Registry';
 atspirootpath = '/org/a11y/atspi/accessible/root';
 atspinullpath = '/org/a11y/atspi/null';
 atspipathprefix = '/org/a11y/atspi/accessible/';
 ifaccessible = 'org.a11y.atspi.Accessible';
 ifcomponent = 'org.a11y.atspi.Component';
 ifaction = 'org.a11y.atspi.Action';
 iftable = 'org.a11y.atspi.Table';
 iftablecell = 'org.a11y.atspi.TableCell';
 ifvalue = 'org.a11y.atspi.Value';
 gridheadermark = -2;      //itemcol of the column header objects
 iftext = 'org.a11y.atspi.Text';
 ifapplication = 'org.a11y.atspi.Application';
 ifprops = 'org.freedesktop.DBus.Properties';
 ifeventobject = 'org.a11y.atspi.Event.Object';
 ifeventwindow = 'org.a11y.atspi.Event.Window';

 //AtspiRole
 role_entry = 79;
 role_check_box = 7;
 role_alert = 2;
 role_dialog = 16;
 role_column_header = 10;
 role_progress_bar = 42;
 role_slider = 51;
 role_filler = 20;
 role_frame = 23;
 role_label = 29;
 role_menu = 33;
 role_page_tab = 37;
 role_page_tab_list = 38;
 role_panel = 39;
 role_push_button = 43;
 role_radio_button = 44;
 role_table = 55;
 role_table_cell = 56;
 role_application = 75;
 role_check_menu_item = 8;
 role_menu_bar = 34;
 role_menu_item = 35;
 role_popup_menu = 41;
 role_radio_menu_item = 45;
 role_separator = 50;

 //AtspiStateType
 state_active = 1;
 state_modal = 16;
 state_checked = 4;
 state_checkable = 41;
 state_editable = 7;
 state_enabled = 8;
 state_focusable = 11;
 state_focused = 12;
 state_opaque = 19;
 state_sensitive = 24;
 state_showing = 25;
 state_single_line = 26;
 state_visible = 30;
 state_expandable = 9;
 state_selectable = 22;
 state_selected = 23;

type
 tatspiobject = class;

 //helps to find out when a widget is destroyed
 twidgetwatcher = class(tcomponent)
  private
   fowner: tatspiobject;
  protected
   procedure notification(acomponent: tcomponent;
                                          operation: toperation); override;
 end;

 treply = record
  msg: pdbusmessage;
  iter: dbusmessageiter;
 end;

 tatspiobject = class(tdbusobject)
  private
   fwidget: twidget;
   fid: int32;
   fisroot: boolean;
   fwatcher: twidgetwatcher;
   fhastext: boolean;
   fiscomponent: boolean;
   fhasaction: boolean;
   fitemindex: int32;       //>= 0: menu item of the menu widget fwidget
   fchecked: boolean;       //last reported checked state of a menu item
   fitemcol: int32;         //column of a grid cell
   fhastable: boolean;
   fhastablecell: boolean;
   fhasvalue: boolean;
   fsel1,fsel2: int32;      //last reported text selection, -1: none
   function defunct(): boolean;
   function getobjectpath(): string;
   function checkalive(const amessage: pdbusmessage): boolean;
   function parentobject(): tatspiobject;
   function childcount(): int32;
   function childobject(const aindex: int32): tatspiobject;
   function indexinparent(): int32;
   function objrole(): card32;
   function objscreenrect(): rectty;
   function objparentrect(): rectty;
   function actionenabled(): boolean;
   procedure runaction();
   procedure h_tableaccessibleat(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
   procedure h_tableindexat(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
   procedure h_tablerowatindex(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
   procedure h_tablecolatindex(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
   procedure h_tablecoldescription(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
   procedure h_tableemptystring(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
   procedure h_tableone(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
   procedure h_tablenull(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
   procedure h_tablecolheader(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
   procedure h_cellcolheaders(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
   procedure h_cellnoheaders(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
   procedure h_cellspan(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
   procedure h_tableemptyarray(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
   procedure h_tablefalse(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
   function accname(): string;
   function acctext(): msestring;
   procedure replyref(const amessage: pdbusmessage; const aobj: tatspiobject);
   procedure replyvariantstring(const amessage: pdbusmessage;
                                                       const avalue: string);
   procedure replyvariantposition(const amessage: pdbusmessage;
                                   const arow,acol: int32);
   procedure replyvariantdouble(const amessage: pdbusmessage;
                                                   const avalue: real);
   procedure replyvariantint(const amessage: pdbusmessage;
                                                       const avalue: int32);
   procedure replyvariantref(const amessage: pdbusmessage;
                                                  const aobj: tatspiobject);
   //Properties
   procedure h_propget(const amessage: pdbusmessage; const adata: pointer;
                                                        var ahandled: boolean);
   procedure h_propgetall(const amessage: pdbusmessage; const adata: pointer;
                                                        var ahandled: boolean);
   //Accessible
   procedure h_getchildren(const amessage: pdbusmessage;
                                const adata: pointer; var ahandled: boolean);
   procedure h_getchildatindex(const amessage: pdbusmessage;
                                const adata: pointer; var ahandled: boolean);
   procedure h_getindexinparent(const amessage: pdbusmessage;
                                const adata: pointer; var ahandled: boolean);
   procedure h_getrole(const amessage: pdbusmessage;
                                const adata: pointer; var ahandled: boolean);
   procedure h_getrolename(const amessage: pdbusmessage;
                                const adata: pointer; var ahandled: boolean);
   procedure h_getstate(const amessage: pdbusmessage;
                                const adata: pointer; var ahandled: boolean);
   procedure h_getattributes(const amessage: pdbusmessage;
                                const adata: pointer; var ahandled: boolean);
   procedure h_getapplication(const amessage: pdbusmessage;
                                const adata: pointer; var ahandled: boolean);
   procedure h_getinterfaces(const amessage: pdbusmessage;
                                const adata: pointer; var ahandled: boolean);
   //Component
   procedure h_getextents(const amessage: pdbusmessage;
                                const adata: pointer; var ahandled: boolean);
   procedure h_contains(const amessage: pdbusmessage;
                                const adata: pointer; var ahandled: boolean);
   procedure h_grabfocus(const amessage: pdbusmessage;
                                const adata: pointer; var ahandled: boolean);
   procedure h_getlayer(const amessage: pdbusmessage;
                                const adata: pointer; var ahandled: boolean);
   //Text
   procedure h_gettext(const amessage: pdbusmessage;
                                const adata: pointer; var ahandled: boolean);
   procedure h_getcaretoffset(const amessage: pdbusmessage;
                                const adata: pointer; var ahandled: boolean);
   procedure h_getnselections(const amessage: pdbusmessage;
                                const adata: pointer; var ahandled: boolean);
   function selrange(out i1,i2: int32): boolean;
   procedure checkselection();
   procedure h_textrange(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
   procedure h_getcharacteratoffset(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
   procedure h_getselection(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
   procedure h_setselection(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
   procedure h_addselection(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
   procedure h_removeselection(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
   procedure h_setcaretoffset(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
   procedure h_textattributes(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
   procedure h_defaultattributes(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
   //Action
   procedure h_getactionname(const amessage: pdbusmessage;
                                const adata: pointer; var ahandled: boolean);
   procedure h_getactiondescription(const amessage: pdbusmessage;
                                const adata: pointer; var ahandled: boolean);
   procedure h_getactions(const amessage: pdbusmessage;
                                const adata: pointer; var ahandled: boolean);
   procedure h_doaction(const amessage: pdbusmessage;
                                const adata: pointer; var ahandled: boolean);
  protected
   procedure registeritems(const sender: idbusservice); override;
   function getpath(): string; override;
  public
   constructor create(const aservice: tdbusservice; const awidget: twidget;
                      const aid: int32; const aitemindex: int32 = -1;
                                            const aitemcol: int32 = -1);
   destructor destroy(); override;
   property widget: twidget read fwidget;
   property itemindex: int32 read fitemindex;
   property itemcol: int32 read fitemcol;
   property objectpath: string read getobjectpath;
 end;

 tatspiserver = class(tobject,iassistiveserver)
  private
   fnext: iassistiveserver;
   fsess: tdbusservice;
   fa11y: tdbusservice;
   froot: tatspiobject;
   fobjects: array of tatspiobject;
   fnextid: int32;
   flastmenuitem: tatspiobject;
   flasttab: tatspiobject;
   flastcell: tatspiobject;
   fdesktopname: string;
   fdesktoppath: string;
   flasterror: string;
   procedure pruneitems();
   procedure checkmenuchecked();
   function connectbus(): boolean;
   function register(): boolean;
  public
   constructor create();
   destructor destroy(); override;
   function start(): boolean;
   procedure stop();
   function objectforwidget(const awidget: twidget): tatspiobject;
   function objectforitem(const awidget: twidget; const aindex: int32;
                                  const acol: int32 = -1): tatspiobject;
   procedure widgetdestroyed(const aobj: tatspiobject);
   procedure emitevent(const aobj: tatspiobject; const ainterface: string;
                const amember: string; const adetail: string;
                                                 const d1,d2: int32);
   procedure emitvaluechanged(const aobj: tatspiobject;
                                                   const avalue: real);
   procedure emittextchanged(const aobj: tatspiobject; const adetail: string;
                    const aoffset,alength: int32; const atext: msestring);
   function objectforclient(const sender: iassistiveclient): tatspiobject;
   property service: tdbusservice read fa11y;
   property root: tatspiobject read froot;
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

var
 server: tatspiserver;
 lasterror: string;

type
 tactionrunner = class
  public
   obj: tatspiobject;
   procedure run(const sender: tobject);
 end;

var
 actionrunner: tactionrunner;
 actiontimer: tsimpletimer;

procedure dbg(const atext: string);
begin
 if atspidebug then begin
  writeln('atspi: ',atext);
  flush(output);
 end;
end;

//raw message helpers

function newreply(const acall: pdbusmessage; out r: treply): boolean;
begin
 r.msg:= dbus_message_new_method_return(acall);
 result:= r.msg <> nil;
 if result then begin
  dbus_message_iter_init_append(r.msg,@r.iter);
 end;
end;

procedure sendreply(const aservice: tdbusservice; var r: treply);
begin
 if r.msg <> nil then begin
  aservice.dbussend(r.msg);
  dbus_message_unref(r.msg);
  r.msg:= nil;
 end;
end;

procedure appendstring(var it: dbusmessageiter; const avalue: string);
var
 pc: pcchar;
begin
 if avalue = '' then begin
  pc:= pcchar(pchar(''));
 end
 else begin
  pc:= pcchar(pchar(avalue));
 end;
 dbus_message_iter_append_basic(@it,DBUS_TYPE_STRING,@pc);
end;

procedure appendobjectpath(var it: dbusmessageiter; const avalue: string);
var
 pc: pcchar;
begin
 pc:= pcchar(pchar(avalue));
 dbus_message_iter_append_basic(@it,DBUS_TYPE_OBJECT_PATH,@pc);
end;

procedure appendint(var it: dbusmessageiter; const avalue: int32);
var
 i1: int32;
begin
 i1:= avalue;
 dbus_message_iter_append_basic(@it,DBUS_TYPE_INT32,@i1);
end;

procedure appenduint(var it: dbusmessageiter; const avalue: card32);
var
 c1: card32;
begin
 c1:= avalue;
 dbus_message_iter_append_basic(@it,DBUS_TYPE_UINT32,@c1);
end;

procedure appendbool(var it: dbusmessageiter; const avalue: boolean);
var
 b1: dbus_bool_t;
begin
 if avalue then begin
  b1:= 1;
 end
 else begin
  b1:= 0;
 end;
 dbus_message_iter_append_basic(@it,DBUS_TYPE_BOOLEAN,@b1);
end;

procedure appendref(var it: dbusmessageiter; const aname,apath: string);
var
 sub: dbusmessageiter;
begin
 dbus_message_iter_open_container(@it,DBUS_TYPE_STRUCT,nil,@sub);
 appendstring(sub,aname);
 appendobjectpath(sub,apath);
 dbus_message_iter_close_container(@it,@sub);
end;

function argint(const amessage: pdbusmessage; const aindex: int32;
                                                    out avalue: int32): boolean;
var
 it: dbusmessageiter;
 i1: int32;
 c1: cint;
begin
 result:= false;
 avalue:= 0;
 if dbus_message_iter_init(amessage,@it) <> 0 then begin
  for i1:= 1 to aindex do begin
   if dbus_message_iter_next(@it) = 0 then begin
    exit;
   end;
  end;
  c1:= dbus_message_iter_get_arg_type(@it);
  if (c1 = DBUS_TYPE_INT32) or (c1 = DBUS_TYPE_UINT32) then begin
   dbus_message_iter_get_basic(@it,@avalue);
   result:= true;
  end;
 end;
end;

function argstring(const amessage: pdbusmessage; const aindex: int32): string;
var
 it: dbusmessageiter;
 i1: int32;
 pc: pcchar;
begin
 result:= '';
 if dbus_message_iter_init(amessage,@it) <> 0 then begin
  for i1:= 1 to aindex do begin
   if dbus_message_iter_next(@it) = 0 then begin
    exit;
   end;
  end;
  if dbus_message_iter_get_arg_type(@it) = DBUS_TYPE_STRING then begin
   pc:= nil;
   dbus_message_iter_get_basic(@it,@pc);
   if pc <> nil then begin
    result:= pchar(pc);
   end;
  end;
 end;
end;

function utf8(const avalue: msestring): string;
begin
 result:= stringtoutf8ansi(avalue);
end;

//widget information

function ac(const w: twidget): iassistiveclient;
begin
 result:= w;
end;

type
 tmenuitemcracker = class(tmenuitem);
 tpopupmenuwidgetcracker = class(tpopupmenuwidget);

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

function menuitemrole(const aitem: tmenuitem): card32;
var
 opt1: menuactionoptionsty;
begin
 opt1:= tmenuitemcracker(aitem).finfo.options;
 if mao_separator in opt1 then begin
  result:= role_separator;
 end
 else begin
  if menuitemhassubmenu(aitem) then begin
   result:= role_menu;
  end
  else begin
   if mao_radiobutton in opt1 then begin
    result:= role_radio_menu_item;
   end
   else begin
    if mao_checkbox in opt1 then begin
     result:= role_check_menu_item;
    end
    else begin
     result:= role_menu_item;
    end;
   end;
  end;
 end;
end;

function menucellrect(const w: twidget; const aindex: int32): rectty;
begin
 result:= nullrect;
 if (w is tpopupmenuwidget) and (aindex >= 0) and
      (aindex < length(tpopupmenuwidgetcracker(w).flayout.cells)) then begin
  result:= tpopupmenuwidgetcracker(w).flayout.cells[aindex].dimouter;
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

function widgetdescription(const w: twidget): msestring;
begin
 if asf_message in ac(w).getassistiveflags() then begin
  result:= ac(w).getassistivetext();      //text of a message box
 end
 else begin
  result:= ac(w).getassistivehint();
 end;
end;

type
 tbuttoncracker = class(tcustombutton);
 tdatabuttoncracker = class(tcustomdatabutton);

function widgethasaction(const w: twidget): boolean;
begin
 result:= (w is tcustombutton) or (w is tcustomdatabutton) or
                                              (w is tcustombooleanedit);
end;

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

function widgetrole(const w: twidget): card32;
var
 fl: assistiveflagsty;
begin
 if w is tpopupmenuwidget then begin
  if mlo_main in tpopupmenuwidgetcracker(w).flayout.options then begin
   result:= role_menu_bar;
  end
  else begin
   result:= role_popup_menu;
  end;
  exit;
 end;
 if w is tcustomtabbar then begin
  result:= role_page_tab_list;
  exit;
 end;
 if w is tcustomslider then begin
  result:= role_slider;
  exit;
 end;
 if w is tcustomprogressbar then begin
  result:= role_progress_bar;
  exit;
 end;
 fl:= ac(w).getassistiveflags();
 if not (asf_toplevel in fl) and (w is tcustombooleanedit) then begin
  if w is tcustombooleaneditradio then begin
   result:= role_radio_button;
  end
  else begin
   result:= role_check_box;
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
    result:= role_frame;
   end;
  end;
 end
 else begin
  if (asf_button in fl) or (w is tcustombutton) then begin
   result:= role_push_button;
  end
  else begin
   if asf_textedit in fl then begin
    result:= role_entry;
   end
   else begin
    if (asf_grid in fl) or (asf_widgetgrid in fl) then begin
     result:= role_table;
    end
    else begin
     if asf_menu in fl then begin
      result:= role_menu;
     end
     else begin
      if (asf_dispwidget in fl) or
         (w is tcustomlabel) or
         ((w.widgetcount = 0) and (widgetcaption(w) <> '')) then begin
       result:= role_label;
      end
      else begin
       if w.widgetcount > 0 then begin
        result:= role_panel;
       end
       else begin
        result:= role_filler;
       end;
      end;
     end;
    end;
   end;
  end;
 end;
end;

function rolename(const arole: card32): string;
begin
 case arole of
  role_entry: result:= 'text';
  role_check_box: result:= 'check box';
  role_radio_button: result:= 'radio button';
  role_frame: result:= 'frame';
  role_dialog: result:= 'dialog';
  role_alert: result:= 'alert';
  role_label: result:= 'label';
  role_menu: result:= 'menu';
  role_panel: result:= 'panel';
  role_push_button: result:= 'push button';
  role_table: result:= 'table';
  role_slider: result:= 'slider';
  role_progress_bar: result:= 'progress bar';
  role_column_header: result:= 'column header';
  role_table_cell: result:= 'table cell';
  role_page_tab: result:= 'page tab';
  role_page_tab_list: result:= 'page tab list';
  role_menu_bar: result:= 'menu bar';
  role_menu_item: result:= 'menu item';
  role_check_menu_item: result:= 'check menu item';
  role_radio_menu_item: result:= 'radio menu item';
  role_popup_menu: result:= 'popup menu';
  role_separator: result:= 'separator';
  role_application: result:= 'application';
  else result:= 'filler';
 end;
end;

procedure setstatebit(var states: array of card32; const abit: int32);
begin
 states[abit shr 5]:= states[abit shr 5] or (card32(1) shl (abit and 31));
end;

procedure widgetstates(const w: twidget; var states: array of card32);
var
 fl: assistiveflagsty;
begin
 states[0]:= 0;
 states[1]:= 0;
 fl:= ac(w).getassistiveflags();
 if not (asf_disabled in fl) then begin
  setstatebit(states,state_enabled);
  setstatebit(states,state_sensitive);
 end;
 if w.canfocus() then begin
  setstatebit(states,state_focusable);
 end;
 if asf_focused in fl then begin
  setstatebit(states,state_focused);
 end;
 if w.showing then begin
  setstatebit(states,state_showing);
  setstatebit(states,state_visible);
 end;
 setstatebit(states,state_opaque);
 if (asf_toplevel in fl) and (w.window = application.activewindow) then begin
  setstatebit(states,state_active);
 end;
 if (asf_toplevel in fl) and w.window.modal then begin
  setstatebit(states,state_modal);
 end;
 if asf_textedit in fl then begin
  setstatebit(states,state_single_line);
  if not (asf_readonly in fl) then begin
   setstatebit(states,state_editable);
  end;
 end;
 if w is tcustombooleanedit then begin
  setstatebit(states,state_checkable);
  if tcustombooleanedit(w).value then begin
   setstatebit(states,state_checked);
  end;
 end;
end;

function menuitemchecked(const w: twidget; const aindex: int32): boolean;
var
 item1: tmenuitem;
begin
 item1:= menuitemof(w,aindex);
 result:= (item1 <> nil) and
          (tmenuitemcracker(item1).finfo.options *
                                  [mao_checkbox,mao_radiobutton] <> []) and
          (as_checked in tmenuitemcracker(item1).finfo.state);
end;

function tabcount(const w: twidget): int32;
begin
 result:= 0;
//tabs is nil while the tab bar is destroyed
 if (w is tcustomtabbar) and (tcustomtabbar(w).tabs <> nil) then begin
  result:= tcustomtabbar(w).tabs.count;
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
 if isgridwidget(w) and (acol >= 0) and (acol < tcustomgrid(w).datacols.count) then begin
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
begin
 result:= nullrect;
 if gridcellvalid(w,arow,acol) then begin
  result:= tcustomgrid(w).cellrect(mgc(acol,arow));
  addpoint1(result.pos,w.clientpos);              //widget relative
 end;
end;

procedure gridcellstates(const w: twidget; const arow,acol: int32;
                                           var states: array of card32);
var
 c1: gridcoordty;
begin
 states[0]:= 0;
 states[1]:= 0;
 if not gridcellvalid(w,arow,acol) then begin
  exit;
 end;
 setstatebit(states,state_enabled);
 setstatebit(states,state_sensitive);
 setstatebit(states,state_selectable);
 setstatebit(states,state_focusable);
 setstatebit(states,state_opaque);
 if w.showing and tcustomgrid(w).cellvisible(mgc(acol,arow)) then begin
  setstatebit(states,state_showing);
  setstatebit(states,state_visible);
 end;
 c1:= gridfocusedcell(w);
 if (c1.row = arow) and (c1.col = acol) then begin
  setstatebit(states,state_selected);
  if w.focused then begin
   setstatebit(states,state_focused);
  end;
 end;
end;

function isvaluewidget(const w: twidget): boolean;
begin
 result:= (w <> nil) and ((w is tcustomslider) or (w is tcustomprogressbar));
end;

function widgetvalue(const w: twidget; out amin,amax,acur,astep: real): boolean;
           //slider: 0..100 (percent), progress bar: valuestart/valuerange
var
 r1: realty;
begin
 result:= false;
 amin:= 0;
 amax:= 100;
 acur:= 0;
 astep:= 1;
 if w is tcustomslider then begin
  r1:= tcustomslider(w).value;
  if r1 <> emptyreal then begin
   acur:= round(r1*100);        //whole percent, no float noise
  end;
  result:= true;
 end
 else begin
  if w is tcustomprogressbar then begin
   with tcustomprogressbar(w) do begin
    if valuerange = 0 then begin
     amin:= 0;
     amax:= 1;
     astep:= 0.01;
    end
    else begin
     amin:= applyrange(0.0,valuerange,valuestart);
     amax:= applyrange(1.0,valuerange,valuestart);
     astep:= valuerange/100;
    end;
    r1:= value;
    if r1 <> emptyreal then begin
     acur:= round(applyrange(r1,valuerange,valuestart)*100)/100;
    end
    else begin
     acur:= amin;
    end;
   end;
   result:= true;
  end;
 end;
end;

function texteditor(const w: twidget): tinplaceedit;
begin
 result:= nil;
 if (w <> nil) and (w is tcustomedit) then begin
  result:= tcustomedit(w).editor;
 end;
end;

procedure textrange(const s: msestring; const aoff,akind: int32;
                                                      out i1,i2: int32);
           //akind: 0 = character, 1 = word, other = whole text
 function isword(const ch: msechar): boolean;
 begin
  result:= (ch <> ' ') and (ch <> #9);
 end;

var
 off: int32;
begin
 off:= aoff;
 if off < 0 then begin
  off:= 0;
 end;
 if off > length(s) then begin
  off:= length(s);
 end;
 case akind of
  0: begin
   i1:= off;
   i2:= off+1;
   if i2 > length(s) then begin
    i2:= length(s);
   end;
   if i1 > i2 then begin
    i1:= i2;
   end;
  end;
  1: begin
   i1:= off;
   while (i1 > 0) and isword(s[i1]) do begin    //s[i1] is char at i1-1
    dec(i1);
   end;
   i2:= off;
   while (i2 < length(s)) and isword(s[i2+1]) do begin
    inc(i2);
   end;
  end;
  else begin
   i1:= 0;
   i2:= length(s);
  end;
 end;
end;

function gridheadervalid(const w: twidget; const acol: int32): boolean;
begin
 result:= isgridwidget(w) and (acol >= 0) and
          (acol < tcustomgrid(w).datacols.count) and
          (tcustomgrid(w).fixrows.count > 0);
end;

function gridheaderrect(const w: twidget; const acol: int32): rectty;
begin
 result:= nullrect;
 if gridheadervalid(w,acol) then begin
  result:= tcustomgrid(w).cellrect(mgc(acol,-1));
  addpoint1(result.pos,w.clientpos);              //widget relative
 end;
end;

procedure gridheaderstates(const w: twidget; const acol: int32;
                                           var states: array of card32);
begin
 states[0]:= 0;
 states[1]:= 0;
 if gridheadervalid(w,acol) then begin
  setstatebit(states,state_enabled);
  setstatebit(states,state_sensitive);
  setstatebit(states,state_opaque);
  if w.showing then begin
   setstatebit(states,state_showing);
   setstatebit(states,state_visible);
  end;
 end;
end;

function virtualitemvalid(const w: twidget; const aindex: int32;
                                          const acol: int32 = -1): boolean;
         //menu item, tab or grid cell exists
begin
 result:= (menuitemof(w,aindex) <> nil) or (tabof(w,aindex) <> nil) or
                          gridcellvalid(w,aindex,acol) or
                          ((acol = gridheadermark) and gridheadervalid(w,aindex));
end;

procedure tabstates(const w: twidget; const aindex: int32;
                                           var states: array of card32);
var
 tab1: ttab;
begin
 states[0]:= 0;
 states[1]:= 0;
 tab1:= tabof(w,aindex);
 if tab1 = nil then begin
  exit;
 end;
 if not (ts_disabled in tab1.state) and w.enabled then begin
  setstatebit(states,state_enabled);
  setstatebit(states,state_sensitive);
  setstatebit(states,state_selectable);
  setstatebit(states,state_focusable);
 end;
 if not (ts_invisible in tab1.state) and w.showing then begin
  setstatebit(states,state_showing);
  setstatebit(states,state_visible);
 end;
 setstatebit(states,state_opaque);
 if tcustomtabbar(w).activetab = aindex then begin
  setstatebit(states,state_selected);
  if w.focused then begin
   setstatebit(states,state_focused);
  end;
 end;
end;

procedure menuitemstates(const w: twidget; const aindex: int32;
                                           var states: array of card32);
var
 item1: tmenuitem;
 st: actionstatesty;
 opt1: menuactionoptionsty;
begin
 states[0]:= 0;
 states[1]:= 0;
 item1:= menuitemof(w,aindex);
 if item1 = nil then begin
  exit;
 end;
 st:= tmenuitemcracker(item1).finfo.state;
 opt1:= tmenuitemcracker(item1).finfo.options;
 if not (as_disabled in st) then begin
  setstatebit(states,state_enabled);
  setstatebit(states,state_sensitive);
  setstatebit(states,state_selectable);
  setstatebit(states,state_focusable);
 end;
 if not (as_invisible in st) and w.showing then begin
  setstatebit(states,state_showing);
  setstatebit(states,state_visible);
 end;
 setstatebit(states,state_opaque);
 if (w is tpopupmenuwidget) and
                       (tpopupmenuwidget(w).activeitem = aindex) then begin
  setstatebit(states,state_selected);
  setstatebit(states,state_focused);
 end;
 if opt1 * [mao_checkbox,mao_radiobutton] <> [] then begin
  setstatebit(states,state_checkable);
  if as_checked in st then begin
   setstatebit(states,state_checked);
  end;
 end;
 if menuitemhassubmenu(item1) then begin
  setstatebit(states,state_expandable);
 end;
end;

function applicationname(): string;
begin
 result:= extractfilename(paramstr(0));
end;

{ twidgetwatcher }

procedure twidgetwatcher.notification(acomponent: tcomponent;
                                                   operation: toperation);
begin
 inherited;
 if (operation = opremove) and (fowner <> nil) and
                                (acomponent = fowner.fwidget) then begin
  fowner.fwidget:= nil;                  //object is defunct from now on
 end;
end;

{ tatspiobject }

constructor tatspiobject.create(const aservice: tdbusservice;
                 const awidget: twidget; const aid: int32;
                 const aitemindex: int32 = -1; const aitemcol: int32 = -1);
begin
 fwidget:= awidget;
 fid:= aid;
 fitemindex:= aitemindex;
 fitemcol:= aitemcol;
 fisroot:= awidget = nil;
 fsel1:= -1;
 fsel2:= -1;
 if fwidget <> nil then begin
  if fitemindex >= 0 then begin
   fhastext:= false;
   fhasaction:= not isgridwidget(fwidget);      //grid cells have no action
   fhastablecell:= isgridwidget(fwidget) and (fitemcol >= 0);
   fchecked:= menuitemchecked(fwidget,fitemindex);   //false for tabs
  end
  else begin
   fhastext:= asf_textedit in ac(fwidget).getassistiveflags();
   fhasaction:= widgethasaction(fwidget);
   fhastable:= isgridwidget(fwidget);
   fhasvalue:= isvaluewidget(fwidget);
  end;
  fiscomponent:= true;
  fwatcher:= twidgetwatcher.create(nil);
  fwatcher.fowner:= self;
  fwidget.freenotification(fwatcher);
 end;
 inherited create(aservice);               //registers the handlers
end;

destructor tatspiobject.destroy();
begin
 if (actionrunner <> nil) and (actionrunner.obj = self) then begin
  actionrunner.obj:= nil;
 end;
 if fwatcher <> nil then begin
  fwatcher.fowner:= nil;
  fwatcher.free();
 end;
 inherited;
end;

function tatspiobject.defunct(): boolean;
begin
 //a widget in twidget.destroy is gone already, the destructors of the
 //descendants have freed their data (for example the tabs of a tab bar)
 result:= not fisroot and ((fwidget = nil) or
          (ws_destroying in fwidget.widgetstate) or
          ((fitemindex >= 0) and
               not virtualitemvalid(fwidget,fitemindex,fitemcol)));
end;

function tatspiobject.getobjectpath(): string;
begin
 if fisroot then begin
  result:= atspirootpath;
 end
 else begin
  result:= atspipathprefix+inttostr(fid);
 end;
end;

function tatspiobject.getpath(): string;
begin
 result:= copy(getobjectpath(),2,maxint);       //without leading '/'
end;

function tatspiobject.checkalive(const amessage: pdbusmessage): boolean;
begin
 result:= not defunct();
 if not result then begin
  fservice.dbuserror(amessage,'org.freedesktop.DBus.Error.UnknownObject',
                                                      'Object is defunct');
 end;
end;

function tatspiobject.parentobject(): tatspiobject;
var
 w: twidget;
begin
 result:= nil;
 if (fitemindex >= 0) and (fwidget <> nil) then begin
  result:= server.objectforwidget(fwidget);     //the menu widget
  exit;
 end;
 if not fisroot and (fwidget <> nil) then begin
  w:= fwidget.parentwidget;
  if (w = nil) or (asf_toplevel in ac(fwidget).getassistiveflags()) then begin
   result:= server.root;
  end
  else begin
   result:= server.objectforwidget(w);
  end;
 end;
end;

function tatspiobject.childcount(): int32;
var
 i1: int32;
 w: twidget;
begin
 result:= 0;
 if fisroot then begin
  for i1:= 0 to application.windowcount-1 do begin
   w:= application.windows[i1].owner;
   if (w <> nil) and w.visible and w.ownswindow() then begin
    inc(result);
   end;
  end;
 end
 else begin
  if (fwidget <> nil) and (fitemindex < 0) then begin
   if ismenuwidget(fwidget) then begin
    result:= menuitemcount(fwidget);
   end
   else begin
    if fwidget is tcustomtabbar then begin
     result:= tabcount(fwidget);
    end
    else begin
     if isgridwidget(fwidget) then begin
      result:= gridrowcount(fwidget)*gridcolcount(fwidget);
     end
     else begin
      result:= fwidget.widgetcount;
     end;
    end;
   end;
  end;
 end;
end;

function tatspiobject.childobject(const aindex: int32): tatspiobject;
var
 i1,i2: int32;
 w: twidget;
begin
 result:= nil;
 if (aindex >= 0) then begin
  if fisroot then begin
   i2:= 0;
   for i1:= 0 to application.windowcount-1 do begin
    w:= application.windows[i1].owner;
    if (w <> nil) and w.visible and w.ownswindow() then begin
     if i2 = aindex then begin
      result:= server.objectforwidget(w);
      exit;
     end;
     inc(i2);
    end;
   end;
  end
  else begin
   if (fwidget <> nil) and (fitemindex < 0) then begin
    if ismenuwidget(fwidget) then begin
     if aindex < menuitemcount(fwidget) then begin
      result:= server.objectforitem(fwidget,aindex);
     end;
    end
    else begin
     if fwidget is tcustomtabbar then begin
      if aindex < tabcount(fwidget) then begin
       result:= server.objectforitem(fwidget,aindex);
      end;
     end
     else begin
      if isgridwidget(fwidget) then begin
       if (gridcolcount(fwidget) > 0) and
                       (aindex < gridrowcount(fwidget)*gridcolcount(fwidget)) then begin
        result:= server.objectforitem(fwidget,aindex div gridcolcount(fwidget),
                                         aindex mod gridcolcount(fwidget));
       end;
      end
      else begin
       if aindex < fwidget.widgetcount then begin
        result:= server.objectforwidget(fwidget.widgets[aindex]);
       end;
      end;
     end;
    end;
   end;
  end;
 end;
end;

function tatspiobject.indexinparent(): int32;
var
 i1,i2: int32;
 w,w1: twidget;
begin
 result:= -1;
 if fitemindex >= 0 then begin
  result:= fitemindex;
  if isgridwidget(fwidget) then begin
   if fitemcol = gridheadermark then begin
    result:= gridrowcount(fwidget)*gridcolcount(fwidget) + fitemindex;
   end
   else begin
    result:= fitemindex*gridcolcount(fwidget) + fitemcol;
   end;
  end;
  exit;
 end;
 if (fwidget <> nil) then begin
  w:= fwidget.parentwidget;
  if (w = nil) or (asf_toplevel in ac(fwidget).getassistiveflags()) then begin
   i2:= 0;
   for i1:= 0 to application.windowcount-1 do begin
    w1:= application.windows[i1].owner;
    if (w1 <> nil) and w1.visible and w1.ownswindow() then begin
     if w1 = fwidget then begin
      result:= i2;
      exit;
     end;
     inc(i2);
    end;
   end;
  end
  else begin
   for i1:= 0 to w.widgetcount-1 do begin
    if w.widgets[i1] = fwidget then begin
     result:= i1;
     exit;
    end;
   end;
  end;
 end;
end;

function tatspiobject.objrole(): card32;
var
 item1: tmenuitem;
begin
 if fisroot then begin
  result:= role_application;
 end
 else begin
  if fitemindex >= 0 then begin
   if isgridwidget(fwidget) then begin
    if fitemcol = gridheadermark then begin
     result:= role_column_header;
    end
    else begin
     result:= role_table_cell;
    end;
   end
   else if fwidget is tcustomtabbar then begin
    result:= role_page_tab;
   end
   else begin
    item1:= menuitemof(fwidget,fitemindex);
    if item1 <> nil then begin
     result:= menuitemrole(item1);
    end
    else begin
     result:= role_menu_item;
    end;
   end;
  end
  else begin
   result:= widgetrole(fwidget);
  end;
 end;
end;

function tatspiobject.objscreenrect(): rectty;
begin
 if fitemindex >= 0 then begin
  if isgridwidget(fwidget) then begin
   if fitemcol = gridheadermark then begin
    result:= translatewidgetrect(
                gridheaderrect(fwidget,fitemindex),fwidget,nil);
   end
   else begin
    result:= translatewidgetrect(
                gridcellrect(fwidget,fitemindex,fitemcol),fwidget,nil);
   end;
  end
  else if fwidget is tcustomtabbar then begin
   result:= translatewidgetrect(
                tcustomtabbar(fwidget).assistivetabrect(fitemindex),fwidget,nil);
  end
  else begin
   result:= translatewidgetrect(menucellrect(fwidget,fitemindex),fwidget,nil);
  end;
 end
 else begin
  result:= fwidget.widgetscreenrect;
 end;
end;

function tatspiobject.objparentrect(): rectty;
begin
 if fitemindex >= 0 then begin
  if isgridwidget(fwidget) then begin
   if fitemcol = gridheadermark then begin
    result:= gridheaderrect(fwidget,fitemindex);
   end
   else begin
    result:= gridcellrect(fwidget,fitemindex,fitemcol);
   end;
  end
  else if fwidget is tcustomtabbar then begin
   result:= tcustomtabbar(fwidget).assistivetabrect(fitemindex);
  end
  else begin
   result:= menucellrect(fwidget,fitemindex);
  end;
 end
 else begin
  result:= fwidget.widgetrect;
 end;
end;

function tatspiobject.actionenabled(): boolean;
var
 item1: tmenuitem;
begin
 result:= false;
 if fwidget <> nil then begin
  if fitemindex >= 0 then begin
   if fwidget is tcustomtabbar then begin
    result:= (tabof(fwidget,fitemindex) <> nil) and
          not (ts_disabled in tabof(fwidget,fitemindex).state);
   end
   else begin
    item1:= menuitemof(fwidget,fitemindex);
    result:= (item1 <> nil) and item1.canactivate;
   end;
  end
  else begin
   result:= fwidget.enabled;
  end;
 end;
end;

procedure tatspiobject.runaction();
var
 item1: tmenuitem;
begin
 if (fwidget <> nil) and not defunct() then begin
  if fitemindex >= 0 then begin
   if fwidget is tcustomtabbar then begin
    if actionenabled() then begin
     tcustomtabbar(fwidget).activetab:= fitemindex;
    end;
   end
   else begin
    item1:= menuitemof(fwidget,fitemindex);
    if (item1 <> nil) and item1.canactivate then begin
     if menuitemhassubmenu(item1) then begin
      tpopupmenuwidget(fwidget).activeitem:= fitemindex;   //opens the submenu
     end
     else begin
      item1.asyncexecute();
     end;
    end;
   end;
  end
  else begin
   widgetdoaction(fwidget);
  end;
 end;
end;

function tatspiobject.accname(): string;
var
 s1: msestring;
begin
 if fisroot then begin
  result:= applicationname();
 end
 else begin
  s1:= '';
  if fwidget <> nil then begin
   if fitemindex >= 0 then begin
    if isgridwidget(fwidget) then begin
     if fitemcol = gridheadermark then begin
      s1:= gridcolcaption(fwidget,fitemindex);
     end
     else begin
      s1:= gridcelltext(fwidget,fitemindex,fitemcol);
     end;
    end
    else if fwidget is tcustomtabbar then begin
     s1:= tabcaption(tabof(fwidget,fitemindex));
    end
    else begin
     s1:= menuitemcaption(menuitemof(fwidget,fitemindex));
    end;
   end
   else begin
    if not ismenuwidget(fwidget) then begin
     s1:= widgetcaption(fwidget);
     if s1 = '' then begin
      s1:= ac(fwidget).getassistivename();
     end;
    end;
   end;
  end;
  result:= utf8(s1);
 end;
end;

function tatspiobject.acctext(): msestring;
begin
 result:= '';
 if fwidget <> nil then begin
  result:= ac(fwidget).getassistivetext();
 end;
end;

procedure tatspiobject.registeritems(const sender: idbusservice);
begin
 sender.registermethodhandler(
        'org.freedesktop.DBus.Introspectable','Introspect',[],@introspect,nil);
 sender.registermethodhandler(ifprops,'Get',[dbt_string,dbt_string],
                                                          @h_propget,nil);
 sender.registermethodhandler(ifprops,'GetAll',[dbt_string],
                                                          @h_propgetall,nil);
 sender.registermethodhandler(ifaccessible,'GetChildren',[],
                                                          @h_getchildren,nil);
 sender.registermethodhandler(ifaccessible,'GetChildAtIndex',[dbt_int32],
                                                      @h_getchildatindex,nil);
 sender.registermethodhandler(ifaccessible,'GetIndexInParent',[],
                                                      @h_getindexinparent,nil);
 sender.registermethodhandler(ifaccessible,'GetRole',[],@h_getrole,nil);
 sender.registermethodhandler(ifaccessible,'GetRoleName',[],
                                                          @h_getrolename,nil);
 sender.registermethodhandler(ifaccessible,'GetLocalizedRoleName',[],
                                                          @h_getrolename,nil);
 sender.registermethodhandler(ifaccessible,'GetState',[],@h_getstate,nil);
 sender.registermethodhandler(ifaccessible,'GetAttributes',[],
                                                       @h_getattributes,nil);
 sender.registermethodhandler(ifaccessible,'GetApplication',[],
                                                      @h_getapplication,nil);
 sender.registermethodhandler(ifaccessible,'GetInterfaces',[],
                                                       @h_getinterfaces,nil);
 if fiscomponent then begin
  sender.registermethodhandler(ifcomponent,'GetExtents',[dbt_uint32],
                                                         @h_getextents,nil);
  sender.registermethodhandler(ifcomponent,'Contains',
                      [dbt_int32,dbt_int32,dbt_uint32],@h_contains,nil);
  sender.registermethodhandler(ifcomponent,'GrabFocus',[],@h_grabfocus,nil);
  sender.registermethodhandler(ifcomponent,'GetLayer',[],@h_getlayer,nil);
 end;
 if fhastext then begin
  sender.registermethodhandler(iftext,'GetText',[dbt_int32,dbt_int32],
                                                           @h_gettext,nil);
  sender.registermethodhandler(iftext,'GetCaretOffset',[],
                                                      @h_getcaretoffset,nil);
  sender.registermethodhandler(iftext,'GetNSelections',[],
                                                      @h_getnselections,nil);
  sender.registermethodhandler(iftext,'GetTextAtOffset',
                  [dbt_int32,dbt_uint32],@h_textrange,pointer(ptrint(0)));
  sender.registermethodhandler(iftext,'GetTextBeforeOffset',
                  [dbt_int32,dbt_uint32],@h_textrange,pointer(ptrint(1)));
  sender.registermethodhandler(iftext,'GetTextAfterOffset',
                  [dbt_int32,dbt_uint32],@h_textrange,pointer(ptrint(2)));
  sender.registermethodhandler(iftext,'GetStringAtOffset',
                  [dbt_int32,dbt_uint32],@h_textrange,pointer(ptrint(3)));
  sender.registermethodhandler(iftext,'GetCharacterAtOffset',
                  [dbt_int32],@h_getcharacteratoffset,nil);
  sender.registermethodhandler(iftext,'GetSelection',
                  [dbt_int32],@h_getselection,nil);
  sender.registermethodhandler(iftext,'SetSelection',
                  [dbt_int32,dbt_int32,dbt_int32],@h_setselection,nil);
  sender.registermethodhandler(iftext,'AddSelection',
                  [dbt_int32,dbt_int32],@h_addselection,nil);
  sender.registermethodhandler(iftext,'RemoveSelection',
                  [dbt_int32],@h_removeselection,nil);
  sender.registermethodhandler(iftext,'SetCaretOffset',
                  [dbt_int32],@h_setcaretoffset,nil);
  sender.registermethodhandler(iftext,'GetAttributes',
                  [dbt_int32],@h_textattributes,pointer(ptrint(0)));
  sender.registermethodhandler(iftext,'GetAttributeRun',
                  [dbt_int32,dbt_boolean],@h_textattributes,pointer(ptrint(1)));
  sender.registermethodhandler(iftext,'GetDefaultAttributes',[],
                                                @h_defaultattributes,nil);
  sender.registermethodhandler(iftext,'GetDefaultAttributeSet',[],
                                                @h_defaultattributes,nil);
 end;
 if fhasaction then begin
  sender.registermethodhandler(ifaction,'GetName',[dbt_int32],
                                                    @h_getactionname,nil);
  sender.registermethodhandler(ifaction,'GetLocalizedName',[dbt_int32],
                                                    @h_getactionname,nil);
  sender.registermethodhandler(ifaction,'GetDescription',[dbt_int32],
                                                    @h_getactiondescription,nil);
  sender.registermethodhandler(ifaction,'GetKeyBinding',[dbt_int32],
                                                    @h_getactiondescription,nil);
  sender.registermethodhandler(ifaction,'GetActions',[],@h_getactions,nil);
  sender.registermethodhandler(ifaction,'DoAction',[dbt_int32],
                                                    @h_doaction,nil);
 end;
 if fhastable then begin
  sender.registermethodhandler(iftable,'GetAccessibleAt',
                  [dbt_int32,dbt_int32],@h_tableaccessibleat,nil);
  sender.registermethodhandler(iftable,'GetIndexAt',
                  [dbt_int32,dbt_int32],@h_tableindexat,nil);
  sender.registermethodhandler(iftable,'GetRowAtIndex',[dbt_int32],
                                                    @h_tablerowatindex,nil);
  sender.registermethodhandler(iftable,'GetColumnAtIndex',[dbt_int32],
                                                    @h_tablecolatindex,nil);
  sender.registermethodhandler(iftable,'GetColumnDescription',[dbt_int32],
                                                    @h_tablecoldescription,nil);
  sender.registermethodhandler(iftable,'GetRowDescription',[dbt_int32],
                                                    @h_tableemptystring,nil);
  sender.registermethodhandler(iftable,'GetRowExtentAt',
                  [dbt_int32,dbt_int32],@h_tableone,nil);
  sender.registermethodhandler(iftable,'GetColumnExtentAt',
                  [dbt_int32,dbt_int32],@h_tableone,nil);
  sender.registermethodhandler(iftable,'GetRowHeader',[dbt_int32],
                                                    @h_tablenull,nil);
  sender.registermethodhandler(iftable,'GetColumnHeader',[dbt_int32],
                                                    @h_tablecolheader,nil);
  sender.registermethodhandler(iftable,'GetSelectedRows',[],
                                                    @h_tableemptyarray,nil);
  sender.registermethodhandler(iftable,'GetSelectedColumns',[],
                                                    @h_tableemptyarray,nil);
  sender.registermethodhandler(iftable,'IsRowSelected',[dbt_int32],
                                                    @h_tablefalse,nil);
  sender.registermethodhandler(iftable,'IsColumnSelected',[dbt_int32],
                                                    @h_tablefalse,nil);
  sender.registermethodhandler(iftable,'IsSelected',
                  [dbt_int32,dbt_int32],@h_tablefalse,nil);
 end;
 if fhastablecell then begin
  sender.registermethodhandler(iftablecell,'GetColumnHeaderCells',[],
                                                    @h_cellcolheaders,nil);
  sender.registermethodhandler(iftablecell,'GetRowHeaderCells',[],
                                                    @h_cellnoheaders,nil);
  sender.registermethodhandler(iftablecell,'GetRowColumnSpan',[],
                                                    @h_cellspan,nil);
 end;
end;

procedure tatspiobject.h_tablecolheader(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 i1: int32;
begin
 dbg('tablecolheader of '+objectpath);
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 if argint(amessage,0,i1) and gridheadervalid(fwidget,i1) then begin
  replyref(amessage,server.objectforitem(fwidget,i1,gridheadermark));
 end
 else begin
  replyref(amessage,nil);
 end;
end;

procedure tatspiobject.h_cellcolheaders(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 sub: dbusmessageiter;
 o1: tatspiobject;
begin
 dbg('cellcolheaders of '+objectpath);
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 if newreply(amessage,r) then begin
  dbus_message_iter_open_container(@r.iter,DBUS_TYPE_ARRAY,pcchar('(so)'),@sub);
  if gridheadervalid(fwidget,fitemcol) then begin
   o1:= server.objectforitem(fwidget,fitemcol,gridheadermark);
   if o1 <> nil then begin
    appendref(sub,fservice.dbusid,o1.objectpath);
   end;
  end;
  dbus_message_iter_close_container(@r.iter,@sub);
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_cellnoheaders(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 sub: dbusmessageiter;
begin
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 if newreply(amessage,r) then begin
  dbus_message_iter_open_container(@r.iter,DBUS_TYPE_ARRAY,pcchar('(so)'),@sub);
  dbus_message_iter_close_container(@r.iter,@sub);
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_cellspan(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
begin
 dbg('cellspan of '+objectpath);
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 if newreply(amessage,r) then begin
  appendbool(r.iter,true);
  appendint(r.iter,fitemindex);            //row
  appendint(r.iter,fitemcol);              //column
  appendint(r.iter,1);                     //row span
  appendint(r.iter,1);                     //column span
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_tableaccessibleat(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r1,c1: int32;
begin
 dbg('tableaccessibleat of '+objectpath);
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 if argint(amessage,0,r1) and argint(amessage,1,c1) then begin
  if gridcellvalid(fwidget,r1,c1) then begin
   replyref(amessage,server.objectforitem(fwidget,r1,c1));
  end
  else begin
   replyref(amessage,nil);
  end;
 end
 else begin
  fservice.dbuserror(amessage,'org.freedesktop.DBus.Error.InvalidArgs',
                                                              'Bad index');
 end;
end;

procedure tatspiobject.h_tableindexat(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r1,c1: int32;
 r: treply;
begin
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 if argint(amessage,0,r1) and argint(amessage,1,c1) then begin
  if newreply(amessage,r) then begin
   if gridcellvalid(fwidget,r1,c1) then begin
    appendint(r.iter,r1*gridcolcount(fwidget)+c1);
   end
   else begin
    appendint(r.iter,-1);
   end;
   sendreply(fservice,r);
  end;
 end
 else begin
  fservice.dbuserror(amessage,'org.freedesktop.DBus.Error.InvalidArgs',
                                                              'Bad index');
 end;
end;

procedure tatspiobject.h_tablerowatindex(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 i1: int32;
 r: treply;
begin
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 if argint(amessage,0,i1) and newreply(amessage,r) then begin
  if (i1 >= 0) and (gridcolcount(fwidget) > 0) then begin
   appendint(r.iter,i1 div gridcolcount(fwidget));
  end
  else begin
   appendint(r.iter,-1);
  end;
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_tablecolatindex(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 i1: int32;
 r: treply;
begin
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 if argint(amessage,0,i1) and newreply(amessage,r) then begin
  if (i1 >= 0) and (gridcolcount(fwidget) > 0) then begin
   appendint(r.iter,i1 mod gridcolcount(fwidget));
  end
  else begin
   appendint(r.iter,-1);
  end;
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_tablecoldescription(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 i1: int32;
 r: treply;
begin
 dbg('tablecoldescription of '+objectpath);
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 if argint(amessage,0,i1) and newreply(amessage,r) then begin
  appendstring(r.iter,utf8(gridcolcaption(fwidget,i1)));
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_tableemptystring(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
begin
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 if newreply(amessage,r) then begin
  appendstring(r.iter,'');
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_tableone(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
begin
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 if newreply(amessage,r) then begin
  appendint(r.iter,1);
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_tablenull(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
begin
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 replyref(amessage,nil);
end;

procedure tatspiobject.h_tableemptyarray(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 sub: dbusmessageiter;
begin
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 if newreply(amessage,r) then begin
  dbus_message_iter_open_container(@r.iter,DBUS_TYPE_ARRAY,pcchar('i'),@sub);
  dbus_message_iter_close_container(@r.iter,@sub);
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_tablefalse(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
begin
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 if newreply(amessage,r) then begin
  appendbool(r.iter,false);
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.replyref(const amessage: pdbusmessage;
                                                  const aobj: tatspiobject);
var
 r: treply;
begin
 if newreply(amessage,r) then begin
  if aobj <> nil then begin
   appendref(r.iter,fservice.dbusid,aobj.objectpath);
  end
  else begin
   appendref(r.iter,'',atspinullpath);
  end;
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.replyvariantstring(const amessage: pdbusmessage;
                                                       const avalue: string);
var
 r: treply;
 sub: dbusmessageiter;
begin
 if newreply(amessage,r) then begin
  dbus_message_iter_open_container(@r.iter,DBUS_TYPE_VARIANT,pcchar('s'),@sub);
  appendstring(sub,avalue);
  dbus_message_iter_close_container(@r.iter,@sub);
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.replyvariantposition(const amessage: pdbusmessage;
                                   const arow,acol: int32);
var
 r: treply;
 sub,sub1: dbusmessageiter;
begin
 if newreply(amessage,r) then begin
  dbus_message_iter_open_container(@r.iter,DBUS_TYPE_VARIANT,pcchar('(ii)'),@sub);
  dbus_message_iter_open_container(@sub,DBUS_TYPE_STRUCT,nil,@sub1);
  appendint(sub1,arow);
  appendint(sub1,acol);
  dbus_message_iter_close_container(@sub,@sub1);
  dbus_message_iter_close_container(@r.iter,@sub);
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.replyvariantdouble(const amessage: pdbusmessage;
                                                   const avalue: real);
var
 r: treply;
 sub: dbusmessageiter;
 d1: double;
begin
 if newreply(amessage,r) then begin
  d1:= avalue;
  dbus_message_iter_open_container(@r.iter,DBUS_TYPE_VARIANT,pcchar('d'),@sub);
  dbus_message_iter_append_basic(@sub,DBUS_TYPE_DOUBLE,@d1);
  dbus_message_iter_close_container(@r.iter,@sub);
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.replyvariantint(const amessage: pdbusmessage;
                                                       const avalue: int32);
var
 r: treply;
 sub: dbusmessageiter;
begin
 if newreply(amessage,r) then begin
  dbus_message_iter_open_container(@r.iter,DBUS_TYPE_VARIANT,pcchar('i'),@sub);
  appendint(sub,avalue);
  dbus_message_iter_close_container(@r.iter,@sub);
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.replyvariantref(const amessage: pdbusmessage;
                                                  const aobj: tatspiobject);
var
 r: treply;
 sub: dbusmessageiter;
begin
 if newreply(amessage,r) then begin
  dbus_message_iter_open_container(@r.iter,DBUS_TYPE_VARIANT,pcchar('(so)'),@sub);
  if aobj <> nil then begin
   appendref(sub,fservice.dbusid,aobj.objectpath);
  end
  else begin
   appendref(sub,'',atspinullpath);
  end;
  dbus_message_iter_close_container(@r.iter,@sub);
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_propget(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 iface,name1: string;
 s1: string;
 d1,d2,d3,d4: real;
begin
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 iface:= argstring(amessage,0);
 name1:= argstring(amessage,1);
 dbg('Get '+iface+'.'+name1+' of '+objectpath);
 if iface = ifaccessible then begin
  if name1 = 'Name' then begin
   replyvariantstring(amessage,accname());
  end
  else begin
   if name1 = 'Description' then begin
    s1:= '';
    if (fwidget <> nil) and (fitemindex < 0) then begin
     s1:= utf8(widgetdescription(fwidget));
    end;
    replyvariantstring(amessage,s1);
   end
   else begin
    if name1 = 'Parent' then begin
     if fisroot then begin
      replyvariantref(amessage,nil);
     end
     else begin
      replyvariantref(amessage,parentobject());
     end;
    end
    else begin
     if name1 = 'ChildCount' then begin
      replyvariantint(amessage,childcount());
     end
     else begin
      if (name1 = 'Locale') or (name1 = 'AccessibleId') then begin
       replyvariantstring(amessage,'');
      end
      else begin
       fservice.dbuserror(amessage,'org.freedesktop.DBus.Error.UnknownProperty',
                                                              'Unknown '+name1);
      end;
     end;
    end;
   end;
  end;
 end
 else begin
  if (iface = ifapplication) and fisroot then begin
   if name1 = 'ToolkitName' then begin
    replyvariantstring(amessage,'MSEgui');
   end
   else begin
    if name1 = 'Version' then begin
     replyvariantstring(amessage,'1.0');
    end
    else begin
     if name1 = 'AtspiVersion' then begin
      replyvariantstring(amessage,'2.1');
     end
     else begin
      if name1 = 'Id' then begin
       replyvariantint(amessage,-1);
      end
      else begin
       fservice.dbuserror(amessage,'org.freedesktop.DBus.Error.UnknownProperty',
                                                              'Unknown '+name1);
      end;
     end;
    end;
   end;
  end
  else begin
   if (iface = iftext) and fhastext then begin
    if name1 = 'CharacterCount' then begin
     replyvariantint(amessage,length(acctext()));
    end
    else begin
     if name1 = 'CaretOffset' then begin
      replyvariantint(amessage,ac(fwidget).getassistivecaretindex());
     end
     else begin
      fservice.dbuserror(amessage,'org.freedesktop.DBus.Error.UnknownProperty',
                                                             'Unknown '+name1);
     end;
    end;
   end
   else begin
    if (iface = ifaction) and fhasaction then begin
     if name1 = 'NActions' then begin
      replyvariantint(amessage,1);
     end
     else begin
      fservice.dbuserror(amessage,
                  'org.freedesktop.DBus.Error.UnknownProperty',
                                                       'Unknown '+name1);
     end;
    end
    else begin
     if (iface = ifvalue) and fhasvalue then begin
      widgetvalue(fwidget,d1,d2,d3,d4);
      if name1 = 'MinimumValue' then begin
       replyvariantdouble(amessage,d1);
      end
      else if name1 = 'MaximumValue' then begin
       replyvariantdouble(amessage,d2);
      end
      else if name1 = 'CurrentValue' then begin
       replyvariantdouble(amessage,d3);
      end
      else if name1 = 'MinimumIncrement' then begin
       replyvariantdouble(amessage,d4);
      end
      else if name1 = 'Text' then begin
       replyvariantstring(amessage,floattostr(d3));
      end
      else begin
       fservice.dbuserror(amessage,
                  'org.freedesktop.DBus.Error.UnknownProperty',
                                                       'Unknown '+name1);
      end;
     end
     else if (iface = iftablecell) and fhastablecell then begin
      if (name1 = 'ColumnSpan') or (name1 = 'RowSpan') then begin
       replyvariantint(amessage,1);
      end
      else begin
       if name1 = 'Table' then begin
        replyvariantref(amessage,server.objectforwidget(fwidget));
       end
       else begin
        if name1 = 'Position' then begin
         replyvariantposition(amessage,fitemindex,fitemcol);
        end
        else begin
         fservice.dbuserror(amessage,
                  'org.freedesktop.DBus.Error.UnknownProperty',
                                                       'Unknown '+name1);
        end;
       end;
      end;
     end
     else if (iface = iftable) and fhastable then begin
      if name1 = 'NRows' then begin
       replyvariantint(amessage,gridrowcount(fwidget));
      end
      else begin
       if name1 = 'NColumns' then begin
        replyvariantint(amessage,gridcolcount(fwidget));
       end
       else begin
        if (name1 = 'NSelectedRows') or (name1 = 'NSelectedColumns') then begin
         replyvariantint(amessage,0);
        end
        else begin
         if (name1 = 'Caption') or (name1 = 'Summary') then begin
          replyvariantref(amessage,nil);
         end
         else begin
          fservice.dbuserror(amessage,
                  'org.freedesktop.DBus.Error.UnknownProperty',
                                                       'Unknown '+name1);
         end;
        end;
       end;
      end;
     end
     else begin
      fservice.dbuserror(amessage,'org.freedesktop.DBus.Error.UnknownInterface',
                                                       'Unknown '+iface);
     end;
    end;
   end;
  end;
 end;
end;

procedure tatspiobject.h_propgetall(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 sub: dbusmessageiter;
begin
 ahandled:= true;
 if newreply(amessage,r) then begin             //empty a{sv}
  dbus_message_iter_open_container(@r.iter,DBUS_TYPE_ARRAY,pcchar('{sv}'),@sub);
  dbus_message_iter_close_container(@r.iter,@sub);
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_getchildren(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 sub: dbusmessageiter;
 i1,c1: int32;
 o1: tatspiobject;
begin
 dbg('getchildren of '+objectpath);
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 if newreply(amessage,r) then begin
  dbus_message_iter_open_container(@r.iter,DBUS_TYPE_ARRAY,pcchar('(so)'),@sub);
  c1:= childcount();
  if fhastable and (c1 > 500) then begin
   c1:= 500;                    //cells are created on demand
  end;
  for i1:= 0 to c1-1 do begin
   o1:= childobject(i1);
   if o1 <> nil then begin
    appendref(sub,fservice.dbusid,o1.objectpath);
   end;
  end;
  dbus_message_iter_close_container(@r.iter,@sub);
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_getchildatindex(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 i1: int32;
begin
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 if argint(amessage,0,i1) then begin
  replyref(amessage,childobject(i1));
 end
 else begin
  fservice.dbuserror(amessage,'org.freedesktop.DBus.Error.InvalidArgs',
                                                              'Bad index');
 end;
end;

procedure tatspiobject.h_getindexinparent(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
begin
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 if newreply(amessage,r) then begin
  appendint(r.iter,indexinparent());
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_getrole(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
begin
 dbg('getrole of '+objectpath);
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 if newreply(amessage,r) then begin
  appenduint(r.iter,objrole());
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_getrolename(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
begin
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 if newreply(amessage,r) then begin
  appendstring(r.iter,rolename(objrole()));
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_getstate(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 sub: dbusmessageiter;
 states: array[0..1] of card32;
 i1: int32;
begin
 dbg('getstate of '+objectpath);
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 if fisroot then begin
  states[0]:= 0;
  states[1]:= 0;
  setstatebit(states,state_enabled);
  setstatebit(states,state_sensitive);
  setstatebit(states,state_showing);
  setstatebit(states,state_visible);
 end
 else begin
  if fitemindex >= 0 then begin
   if isgridwidget(fwidget) then begin
    if fitemcol = gridheadermark then begin
     gridheaderstates(fwidget,fitemindex,states);
    end
    else begin
     gridcellstates(fwidget,fitemindex,fitemcol,states);
    end;
   end
   else if fwidget is tcustomtabbar then begin
    tabstates(fwidget,fitemindex,states);
   end
   else begin
    menuitemstates(fwidget,fitemindex,states);
   end;
  end
  else begin
   widgetstates(fwidget,states);
  end;
 end;
 if newreply(amessage,r) then begin
  dbus_message_iter_open_container(@r.iter,DBUS_TYPE_ARRAY,pcchar('u'),@sub);
  for i1:= 0 to 1 do begin
   appenduint(sub,states[i1]);
  end;
  dbus_message_iter_close_container(@r.iter,@sub);
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_getattributes(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 sub: dbusmessageiter;
begin
 ahandled:= true;
 if newreply(amessage,r) then begin             //empty a{ss}
  dbus_message_iter_open_container(@r.iter,DBUS_TYPE_ARRAY,pcchar('{ss}'),@sub);
  dbus_message_iter_close_container(@r.iter,@sub);
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_getapplication(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
begin
 ahandled:= true;
 replyref(amessage,server.root);
end;

procedure tatspiobject.h_getinterfaces(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 sub: dbusmessageiter;
begin
 dbg('getinterfaces of '+objectpath);
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 if newreply(amessage,r) then begin
  dbus_message_iter_open_container(@r.iter,DBUS_TYPE_ARRAY,pcchar('s'),@sub);
  appendstring(sub,ifaccessible);
  if fisroot then begin
   appendstring(sub,ifapplication);
  end;
  if fiscomponent then begin
   appendstring(sub,ifcomponent);
  end;
  if fhastext then begin
   appendstring(sub,iftext);
  end;
  if fhasaction then begin
   appendstring(sub,ifaction);
  end;
  if fhastable then begin
   appendstring(sub,iftable);
  end;
  if fhastablecell then begin
   appendstring(sub,iftablecell);
  end;
  if fhasvalue then begin
   appendstring(sub,ifvalue);
  end;
  dbus_message_iter_close_container(@r.iter,@sub);
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_getextents(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 sub: dbusmessageiter;
 ctype: int32;
 rect1,rect2: rectty;
begin
 dbg('getextents of '+objectpath);
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 argint(amessage,0,ctype);
 rect1:= objscreenrect();                          //screen
 case ctype of
  1: begin                                       //window
   rect2:= fwidget.rootwidget.widgetscreenrect;
   rect1.x:= rect1.x - rect2.x;
   rect1.y:= rect1.y - rect2.y;
  end;
  2: begin                                       //parent
   rect1:= objparentrect();
  end;
 end;
 if newreply(amessage,r) then begin
  dbus_message_iter_open_container(@r.iter,DBUS_TYPE_STRUCT,nil,@sub);
  appendint(sub,rect1.x);
  appendint(sub,rect1.y);
  appendint(sub,rect1.cx);
  appendint(sub,rect1.cy);
  dbus_message_iter_close_container(@r.iter,@sub);
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_contains(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 x,y,ctype: int32;
 rect1,rect2: rectty;
begin
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 argint(amessage,0,x);
 argint(amessage,1,y);
 argint(amessage,2,ctype);
 rect1:= objscreenrect();
 if ctype = 1 then begin
  rect2:= fwidget.rootwidget.widgetscreenrect;
  rect1.x:= rect1.x - rect2.x;
  rect1.y:= rect1.y - rect2.y;
 end;
 if newreply(amessage,r) then begin
  appendbool(r.iter,pointinrect(makepoint(x,y),rect1));
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_grabfocus(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
begin
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 if newreply(amessage,r) then begin
  if fitemindex >= 0 then begin
   if isgridwidget(fwidget) then begin
    if fitemcol >= 0 then begin
     tcustomgrid(fwidget).focuscell(mgc(fitemcol,fitemindex));
    end;
   end
   else if fwidget is tcustomtabbar then begin
    runaction();
   end
   else begin
    tpopupmenuwidget(fwidget).activeitem:= fitemindex;
   end;
   appendbool(r.iter,true);
  end
  else begin
   appendbool(r.iter,fwidget.setfocus());
  end;
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_getlayer(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
begin
 ahandled:= true;
 if newreply(amessage,r) then begin
  if fisroot or ((fitemindex < 0) and
               (asf_toplevel in ac(fwidget).getassistiveflags())) then begin
   appenduint(r.iter,7);                         //ATSPI_LAYER_WINDOW
  end
  else begin
   appenduint(r.iter,3);                         //ATSPI_LAYER_WIDGET
  end;
  sendreply(fservice,r);
 end;
end;

procedure tactionrunner.run(const sender: tobject);
var
 o1: tatspiobject;
begin
 o1:= obj;
 obj:= nil;
 if (o1 <> nil) and not o1.defunct() then begin
  o1.runaction();
 end;
end;

procedure tatspiobject.h_getactionname(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
begin
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 if newreply(amessage,r) then begin
  appendstring(r.iter,'click');
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_getactiondescription(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
begin
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 if newreply(amessage,r) then begin
  appendstring(r.iter,'');
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_getactions(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 arr,st: dbusmessageiter;
begin
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 if newreply(amessage,r) then begin
  dbus_message_iter_open_container(@r.iter,DBUS_TYPE_ARRAY,pcchar('(sss)'),
                                                                       @arr);
  dbus_message_iter_open_container(@arr,DBUS_TYPE_STRUCT,nil,@st);
  appendstring(st,'click');
  appendstring(st,'');
  appendstring(st,'');
  dbus_message_iter_close_container(@arr,@st);
  dbus_message_iter_close_container(@r.iter,@arr);
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_doaction(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 i1: int32;
 bo1: boolean;
begin
 dbg('doaction of '+objectpath);
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 argint(amessage,0,i1);
 bo1:= (i1 = 0) and fhasaction and (fwidget <> nil) and actionenabled();
 if newreply(amessage,r) then begin             //answer first
  appendbool(r.iter,bo1);
  sendreply(fservice,r);
 end;
 if bo1 then begin                              //run it from the event loop,
  if actionrunner = nil then begin              //it could open a modal form
   actionrunner:= tactionrunner.create();
   actiontimer:= tsimpletimer.create(1,@actionrunner.run,false,[to_single]);
  end;
  actionrunner.obj:= self;
  actiontimer.restart();
 end;
end;

procedure tatspiobject.h_gettext(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 i1,i2: int32;
 s1: msestring;
begin
 dbg('gettext of '+objectpath);
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 argint(amessage,0,i1);
 argint(amessage,1,i2);
 s1:= acctext();
 if (i2 < 0) or (i2 > length(s1)) then begin
  i2:= length(s1);
 end;
 if i1 < 0 then begin
  i1:= 0;
 end;
 if i1 > i2 then begin
  i1:= i2;
 end;
 if newreply(amessage,r) then begin
  appendstring(r.iter,utf8(copy(s1,i1+1,i2-i1)));
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_getcaretoffset(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
begin
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 if newreply(amessage,r) then begin
  appendint(r.iter,ac(fwidget).getassistivecaretindex());
  sendreply(fservice,r);
 end;
end;

function tatspiobject.selrange(out i1,i2: int32): boolean;
var
 ed: tinplaceedit;
begin
 result:= false;
 i1:= 0;
 i2:= 0;
 ed:= texteditor(fwidget);
 if (ed <> nil) and (ed.sellength > 0) then begin
  i1:= ed.selstart;
  i2:= i1 + ed.sellength;
  result:= true;
 end;
end;

procedure tatspiobject.checkselection();
var
 i1,i2: int32;
begin
 if not selrange(i1,i2) then begin
  i1:= -1;
  i2:= -1;
 end;
 if (i1 <> fsel1) or (i2 <> fsel2) then begin
  fsel1:= i1;
  fsel2:= i2;
  server.emitevent(self,ifeventobject,'TextSelectionChanged','',0,0);
 end;
end;

procedure tatspiobject.h_getnselections(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 i1,i2: int32;
begin
 ahandled:= true;
 if newreply(amessage,r) then begin
  if selrange(i1,i2) then begin
   appendint(r.iter,1);
  end
  else begin
   appendint(r.iter,0);
  end;
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_textrange(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
         //adata: 0 = at offset, 1 = before, 2 = after, 3 = string at offset
var
 r: treply;
 off,kind,i1,i2,j1,j2: int32;
 mode: int32;
 s1: msestring;
begin
 dbg('textrange of '+objectpath);
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 mode:= ptrint(adata);
 argint(amessage,0,off);
 argint(amessage,1,kind);
 s1:= acctext();
 if mode <> 3 then begin           //boundary type: word start/end -> word
  if (kind = 1) or (kind = 2) then begin
   kind:= 1;
  end
  else begin
   if kind <> 0 then begin
    kind:= 9;                      //whole text
   end;
  end;
 end;
 textrange(s1,off,kind,i1,i2);
 case mode of
  1: begin                         //before
   if i1 > 0 then begin
    textrange(s1,i1-1,kind,j1,j2);
    i1:= j1;
    i2:= j2;
   end
   else begin
    i2:= 0;
   end;
  end;
  2: begin                         //after
   if i2 < length(s1) then begin
    textrange(s1,i2,kind,j1,j2);
    i1:= j1;
    i2:= j2;
   end
   else begin
    i1:= length(s1);
   end;
  end;
 end;
 if newreply(amessage,r) then begin
  appendstring(r.iter,utf8(copy(s1,i1+1,i2-i1)));
  appendint(r.iter,i1);
  appendint(r.iter,i2);
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_getcharacteratoffset(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 off: int32;
 s1: msestring;
begin
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 argint(amessage,0,off);
 s1:= acctext();
 if newreply(amessage,r) then begin
  if (off >= 0) and (off < length(s1)) then begin
   appendint(r.iter,ord(s1[off+1]));
  end
  else begin
   appendint(r.iter,0);
  end;
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_getselection(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 num,i1,i2: int32;
begin
 dbg('getselection of '+objectpath);
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 argint(amessage,0,num);
 if (num <> 0) or not selrange(i1,i2) then begin
  i1:= 0;
  i2:= 0;
 end;
 if newreply(amessage,r) then begin
  appendint(r.iter,i1);
  appendint(r.iter,i2);
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_setselection(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 num,i1,i2: int32;
 ed: tinplaceedit;
 ok: boolean;
begin
 dbg('setselection of '+objectpath);
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 argint(amessage,0,num);
 argint(amessage,1,i1);
 argint(amessage,2,i2);
 ed:= texteditor(fwidget);
 ok:= (ed <> nil) and (num = 0) and (i2 > i1) and (i1 >= 0);
 if ok then begin
  ed.selstart:= i1;
  ed.sellength:= i2-i1;
 end;
 if newreply(amessage,r) then begin
  appendbool(r.iter,ok);
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_addselection(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 i1,i2: int32;
 ed: tinplaceedit;
 ok: boolean;
begin
 dbg('addselection of '+objectpath);
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 argint(amessage,0,i1);
 argint(amessage,1,i2);
 ed:= texteditor(fwidget);
 ok:= (ed <> nil) and (i2 > i1) and (i1 >= 0) and (ed.sellength = 0);
 if ok then begin
  ed.selstart:= i1;
  ed.sellength:= i2-i1;
 end;
 if newreply(amessage,r) then begin
  appendbool(r.iter,ok);
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_removeselection(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 num: int32;
 ed: tinplaceedit;
 ok: boolean;
begin
 dbg('removeselection of '+objectpath);
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 argint(amessage,0,num);
 ed:= texteditor(fwidget);
 ok:= (ed <> nil) and (num = 0) and (ed.sellength > 0);
 if ok then begin
  ed.sellength:= 0;
 end;
 if newreply(amessage,r) then begin
  appendbool(r.iter,ok);
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_setcaretoffset(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 off: int32;
 ed: tinplaceedit;
 ok: boolean;
begin
 dbg('setcaretoffset of '+objectpath);
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 argint(amessage,0,off);
 ed:= texteditor(fwidget);
 ok:= (ed <> nil) and (off >= 0) and (off <= length(acctext()));
 if ok then begin
  ed.curindex:= off;
 end;
 if newreply(amessage,r) then begin
  appendbool(r.iter,ok);
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_textattributes(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
         //no attributes, the whole text is one run
var
 r: treply;
 sub: dbusmessageiter;
begin
 ahandled:= true;
 if not checkalive(amessage) then begin
  exit;
 end;
 if newreply(amessage,r) then begin
  dbus_message_iter_open_container(@r.iter,DBUS_TYPE_ARRAY,pcchar('{ss}'),@sub);
  dbus_message_iter_close_container(@r.iter,@sub);
  appendint(r.iter,0);
  appendint(r.iter,length(acctext()));
  sendreply(fservice,r);
 end;
end;

procedure tatspiobject.h_defaultattributes(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 sub: dbusmessageiter;
begin
 ahandled:= true;
 if newreply(amessage,r) then begin
  dbus_message_iter_open_container(@r.iter,DBUS_TYPE_ARRAY,pcchar('{ss}'),@sub);
  dbus_message_iter_close_container(@r.iter,@sub);
  sendreply(fservice,r);
 end;
end;

{ tatspiserver }

constructor tatspiserver.create();
begin
 fnextid:= 1;
end;

destructor tatspiserver.destroy();
begin
 stop();
 inherited;
end;

function tatspiserver.connectbus(): boolean;
var
 addr: string;
begin
 result:= false;
 addr:= '';
 fsess:= tdbusservice.create();
 if not fsess.connect() then begin
  flasterror:= 'session bus: '+dbuslasterror;
  exit;
 end;
 if not fsess.dbuscallmethod('org.a11y.Bus','/org/a11y/bus','org.a11y.Bus',
                         'GetAddress',[],[dbt_string],[@addr]) then begin
  flasterror:= 'GetAddress: '+dbuslasterror;
  exit;
 end;
 fa11y:= tdbusservice.create();
 if not fa11y.connectaddress(addr) then begin
  flasterror:= 'accessibility bus: '+dbuslasterror;
  exit;
 end;
 result:= true;
end;

function tatspiserver.register(): boolean;
var
 m,m1: pdbusmessage;
 it,sub,sub1: dbusmessageiter;
 er: DBusError;
 pc: pcchar;
begin
 result:= false;
 m:= dbus_message_new_method_call(pcchar(atspiregistry),pcchar(atspirootpath),
                                 pcchar('org.a11y.atspi.Socket'),pcchar('Embed'));
 if m = nil then begin
  flasterror:= 'no memory';
  exit;
 end;
 dbus_message_iter_init_append(m,@it);
 appendref(it,fa11y.dbusid,atspirootpath);
 dbus_error_init(@er);
 m1:= dbus_connection_send_with_reply_and_block(fa11y.connection,m,5000,@er);
 dbus_message_unref(m);
 if m1 = nil then begin
  if er.message <> nil then begin
   flasterror:= 'Embed: '+pchar(er.message);
  end
  else begin
   flasterror:= 'Embed failed';
  end;
  dbus_error_free(@er);
  exit;
 end;
 //reply: (so) reference of the desktop
 fdesktopname:= '';
 fdesktoppath:= atspinullpath;
 if dbus_message_iter_init(m1,@it) <> 0 then begin
  if dbus_message_iter_get_arg_type(@it) = DBUS_TYPE_STRUCT then begin
   dbus_message_iter_recurse(@it,@sub);
   pc:= nil;
   dbus_message_iter_get_basic(@sub,@pc);
   if pc <> nil then begin
    fdesktopname:= pchar(pc);
   end;
   dbus_message_iter_next(@sub);
   pc:= nil;
   dbus_message_iter_get_basic(@sub,@pc);
   if pc <> nil then begin
    fdesktoppath:= pchar(pc);
   end;
  end;
 end;
 dbus_message_unref(m1);
 result:= true;
end;

function tatspiserver.start(): boolean;
begin
 result:= false;
 flasterror:= '';
 if (fa11y <> nil) then begin
  result:= true;
  exit;
 end;
 try
  if not connectbus() then begin
   stop();
   exit;
 end;
  froot:= tatspiobject.create(fa11y,nil,0);
  setlength(fobjects,1);
  fobjects[0]:= froot;
  if not register() then begin
   stop();
   exit;
  end;
  fnext:= assistiveserver;                      //chain
  assistiveserver:= self;
  result:= true;
 except
  on e: exception do begin
   flasterror:= e.message;
   stop();
  end;
 end;
end;

procedure tatspiserver.stop();
var
 i1: int32;
begin
 if iassistiveserver(self) = assistiveserver then begin
  assistiveserver:= fnext;
 end;
 fnext:= nil;
 for i1:= 0 to high(fobjects) do begin
  fobjects[i1].free();
 end;
 fobjects:= nil;
 flastmenuitem:= nil;
 flasttab:= nil;
 flastcell:= nil;
 froot:= nil;
 fa11y.free();
 fa11y:= nil;
 fsess.free();
 fsess:= nil;
end;

function tatspiserver.objectforwidget(const awidget: twidget): tatspiobject;
var
 i1: int32;
begin
 result:= nil;
 if awidget <> nil then begin
  for i1:= 0 to high(fobjects) do begin
   if (fobjects[i1].widget = awidget) and
                                         (fobjects[i1].itemindex < 0) then begin
    result:= fobjects[i1];
    exit;
   end;
  end;
  if fa11y <> nil then begin
   result:= tatspiobject.create(fa11y,awidget,fnextid);
   inc(fnextid);
   setlength(fobjects,length(fobjects)+1);
   fobjects[high(fobjects)]:= result;
  end;
 end;
end;

function tatspiserver.objectforitem(const awidget: twidget;
                    const aindex: int32; const acol: int32 = -1): tatspiobject;
var
 i1: int32;
begin
 result:= nil;
 if (awidget <> nil) and (aindex >= 0) then begin
  for i1:= 0 to high(fobjects) do begin
   if (fobjects[i1].widget = awidget) and
                                    (fobjects[i1].itemindex = aindex) and
                                    (fobjects[i1].itemcol = acol) then begin
    result:= fobjects[i1];
    exit;
   end;
  end;
  if fa11y <> nil then begin
   pruneitems();
   result:= tatspiobject.create(fa11y,awidget,fnextid,aindex,acol);
   inc(fnextid);
   setlength(fobjects,length(fobjects)+1);
   fobjects[high(fobjects)]:= result;
  end;
 end;
end;

procedure tatspiserver.pruneitems();
         //frees the objects of closed menus if there are many of them
var
 i1,i2,c1: int32;
begin
 c1:= 0;
 for i1:= 0 to high(fobjects) do begin
  if (fobjects[i1].itemindex >= 0) and fobjects[i1].defunct() then begin
   inc(c1);
  end;
 end;
 if c1 > 100 then begin
  i2:= 0;
  for i1:= 0 to high(fobjects) do begin
   if (fobjects[i1].itemindex >= 0) and fobjects[i1].defunct() then begin
    if fobjects[i1] = flastmenuitem then begin
     flastmenuitem:= nil;
    end;
    if fobjects[i1] = flasttab then begin
     flasttab:= nil;
    end;
    if fobjects[i1] = flastcell then begin
     flastcell:= nil;
    end;
    fobjects[i1].free();
   end
   else begin
    fobjects[i2]:= fobjects[i1];
    inc(i2);
   end;
  end;
  setlength(fobjects,i2);
 end;
end;

procedure tatspiserver.checkmenuchecked();
         //emits StateChanged checked for menu items whose state changed
var
 i1: int32;
 b1: boolean;
 o1: tatspiobject;
begin
 if fa11y <> nil then begin
  for i1:= 0 to high(fobjects) do begin
   o1:= fobjects[i1];
   if (o1.itemindex >= 0) and not o1.defunct() then begin
    b1:= menuitemchecked(o1.fwidget,o1.itemindex);
    if b1 <> o1.fchecked then begin
     o1.fchecked:= b1;
     dbg('checked changed '+inttostr(o1.fid)+' '+inttostr(ord(b1)));
     emitevent(o1,ifeventobject,'StateChanged','checked',ord(b1),0);
    end;
   end;
  end;
 end;
end;

procedure tatspiserver.widgetdestroyed(const aobj: tatspiobject);
begin
 //the object stays registered and answers with UnknownObject
end;

procedure tatspiserver.emitevent(const aobj: tatspiobject;
               const ainterface: string; const amember: string;
               const adetail: string; const d1,d2: int32);
var
 m: pdbusmessage;
 it,sub: dbusmessageiter;
 i1: int32;
begin
 if (aobj = nil) or (fa11y = nil) then begin
  exit;
 end;
 dbg('event '+ainterface+'.'+amember+' '+adetail+' '+inttostr(d1)+
                                                    ' from '+aobj.objectpath);
 m:= dbus_message_new_signal(pcchar(aobj.objectpath),pcchar(ainterface),
                                                            pcchar(amember));
 if m = nil then begin
  exit;
 end;
 dbus_message_iter_init_append(m,@it);
 appendstring(it,adetail);
 appendint(it,d1);
 appendint(it,d2);
 dbus_message_iter_open_container(@it,DBUS_TYPE_VARIANT,pcchar('i'),@sub);
 i1:= 0;
 appendint(sub,i1);
 dbus_message_iter_close_container(@it,@sub);
 dbus_message_iter_open_container(@it,DBUS_TYPE_ARRAY,pcchar('{sv}'),@sub);
 dbus_message_iter_close_container(@it,@sub);
 fa11y.dbussend(m);
 dbus_message_unref(m);
end;

procedure tatspiserver.emitvaluechanged(const aobj: tatspiobject;
                                                   const avalue: real);
var
 m: pdbusmessage;
 it,sub: dbusmessageiter;
 d1: double;
begin
 if (aobj = nil) or (fa11y = nil) then begin
  exit;
 end;
 dbg('valuechanged '+floattostr(avalue)+' from '+aobj.objectpath);
 m:= dbus_message_new_signal(pcchar(aobj.objectpath),pcchar(ifeventobject),
                                                     pcchar('PropertyChange'));
 if m = nil then begin
  exit;
 end;
 dbus_message_iter_init_append(m,@it);
 appendstring(it,'accessible-value');
 appendint(it,0);
 appendint(it,0);
 dbus_message_iter_open_container(@it,DBUS_TYPE_VARIANT,pcchar('d'),@sub);
 d1:= avalue;
 dbus_message_iter_append_basic(@sub,DBUS_TYPE_DOUBLE,@d1);
 dbus_message_iter_close_container(@it,@sub);
 dbus_message_iter_open_container(@it,DBUS_TYPE_ARRAY,pcchar('{sv}'),@sub);
 dbus_message_iter_close_container(@it,@sub);
 fa11y.dbussend(m);
 dbus_message_unref(m);
end;

procedure tatspiserver.emittextchanged(const aobj: tatspiobject;
               const adetail: string; const aoffset,alength: int32;
                                                    const atext: msestring);
var
 m: pdbusmessage;
 it,sub: dbusmessageiter;
begin
 if (aobj = nil) or (fa11y = nil) then begin
  exit;
 end;
 dbg('textchanged '+adetail+' '+inttostr(aoffset)+' '+inttostr(alength)+
                                                    ' from '+aobj.objectpath);
 m:= dbus_message_new_signal(pcchar(aobj.objectpath),pcchar(ifeventobject),
                                                     pcchar('TextChanged'));
 if m = nil then begin
  exit;
 end;
 dbus_message_iter_init_append(m,@it);
 appendstring(it,adetail);
 appendint(it,aoffset);
 appendint(it,alength);
 dbus_message_iter_open_container(@it,DBUS_TYPE_VARIANT,pcchar('s'),@sub);
 appendstring(sub,utf8(atext));
 dbus_message_iter_close_container(@it,@sub);
 dbus_message_iter_open_container(@it,DBUS_TYPE_ARRAY,pcchar('{sv}'),@sub);
 dbus_message_iter_close_container(@it,@sub);
 fa11y.dbussend(m);
 dbus_message_unref(m);
end;

function tatspiserver.objectforclient(
                         const sender: iassistiveclient): tatspiobject;
begin
 result:= nil;
 if (sender <> nil) and (sender.getassistivewidget() <> nil) then begin
  result:= objectforwidget(twidget(sender.getassistivewidget()));
 end;
end;

//iassistiveserver, events are forwarded to the previous server

procedure tatspiserver.doapplicationactivated();
begin
 if fnext <> nil then begin
  fnext.doapplicationactivated();
 end;
end;

procedure tatspiserver.doapplicationdeactivated();
begin
 if fnext <> nil then begin
  fnext.doapplicationdeactivated();
 end;
end;

procedure tatspiserver.dowindowactivated(const sender: iassistiveclient);
var
 o1: tatspiobject;
 w1: twidget;
begin
 if (sender <> nil) and (sender.getassistivewidget() <> nil) then begin
  o1:= objectforwidget(twidget(sender.getassistivewidget()));
  emitevent(o1,ifeventwindow,'Activate','',0,0);
  emitevent(o1,ifeventobject,'StateChanged','active',1,0);
  w1:= twidget(sender.getassistivewidget()).window.focusedwidget;
  if w1 <> nil then begin                //announce the focused widget again
   emitevent(objectforwidget(w1),ifeventobject,'StateChanged','focused',1,0);
  end;
 end;
 if fnext <> nil then begin
  fnext.dowindowactivated(sender);
 end;
end;

procedure tatspiserver.dowindowdeactivated(const sender: iassistiveclient);
var
 o1: tatspiobject;
begin
 if (sender <> nil) and (sender.getassistivewidget() <> nil) then begin
  o1:= objectforwidget(twidget(sender.getassistivewidget()));
  emitevent(o1,ifeventwindow,'Deactivate','',0,0);
  emitevent(o1,ifeventobject,'StateChanged','active',0,0);
 end;
 if fnext <> nil then begin
  fnext.dowindowdeactivated(sender);
 end;
end;

procedure tatspiserver.dowindowclosed(const sender: iassistiveclient);
begin
 if fnext <> nil then begin
  fnext.dowindowclosed(sender);
 end;
end;

procedure tatspiserver.doenter(const sender: iassistiveclient);
begin
 dbg('doenter');
 if fnext <> nil then begin
  fnext.doenter(sender);
 end;
end;

procedure tatspiserver.doactivate(const sender: iassistiveclient);
begin
 if fnext <> nil then begin
  fnext.doactivate(sender);
 end;
end;

procedure tatspiserver.dodeactivate(const sender: iassistiveclient);
begin
 if fnext <> nil then begin
  fnext.dodeactivate(sender);
 end;
end;

procedure tatspiserver.doclientmouseevent(const sender: iassistiveclient;
                                          const info: mouseeventinfoty);
begin
 if fnext <> nil then begin
  fnext.doclientmouseevent(sender,info);
 end;
end;

procedure tatspiserver.dofocuschanged(const sender: iassistiveclient;
                                const oldwidget,newwidget: iassistiveclient);
var
 o1: tatspiobject;
 w1: twidget;
 c1: gridcoordty;
begin
 dbg('dofocuschanged');
 checkmenuchecked();
 if (oldwidget <> nil) and (oldwidget.getassistivewidget() <> nil) then begin
  o1:= objectforwidget(twidget(oldwidget.getassistivewidget()));
  emitevent(o1,ifeventobject,'StateChanged','focused',0,0);
  if (flasttab <> nil) and not flasttab.defunct() and
         (flasttab.widget = twidget(oldwidget.getassistivewidget())) then begin
   emitevent(flasttab,ifeventobject,'StateChanged','focused',0,0);
  end;
  if (flastcell <> nil) and not flastcell.defunct() and
         (flastcell.widget = twidget(oldwidget.getassistivewidget())) then begin
   emitevent(flastcell,ifeventobject,'StateChanged','focused',0,0);
  end;
 end;
 if (newwidget <> nil) and (newwidget.getassistivewidget() <> nil) then begin
  o1:= objectforwidget(twidget(newwidget.getassistivewidget()));
  emitevent(o1,ifeventobject,'StateChanged','focused',1,0);
  w1:= twidget(newwidget.getassistivewidget());
  if (w1 is tcustomtabbar) and (tcustomtabbar(w1).activetab >= 0) then begin
   o1:= objectforitem(w1,tcustomtabbar(w1).activetab);
   if (o1 <> nil) and not o1.defunct() then begin
    flasttab:= o1;
    emitevent(o1,ifeventobject,'StateChanged','focused',1,0);
   end;
  end;
  if isgridwidget(w1) then begin
   c1:= gridfocusedcell(w1);
   if gridcellvalid(w1,c1.row,c1.col) then begin
    o1:= objectforitem(w1,c1.row,c1.col);
    if (o1 <> nil) and not o1.defunct() then begin
     flastcell:= o1;
     emitevent(o1,ifeventobject,'StateChanged','focused',1,0);
    end;
   end;
  end;
 end;
 if fnext <> nil then begin
  fnext.dofocuschanged(sender,oldwidget,newwidget);
 end;
end;

procedure tatspiserver.dokeydown(const sender: iassistiveclient;
                                        const info: keyeventinfoty);
begin
 if fnext <> nil then begin
  fnext.dokeydown(sender,info);
 end;
end;

procedure tatspiserver.dochange(const sender: iassistiveclient);
var
 o1: tatspiobject;
 w1: twidget;
 d1,d2,d3,d4: real;
begin
 if (sender <> nil) and (sender.getassistivewidget() <> nil) then begin
  w1:= twidget(sender.getassistivewidget());
  if w1 is tcustombooleanedit then begin       //check box, radio button
   o1:= objectforwidget(w1);
   if tcustombooleanedit(w1).value then begin
    emitevent(o1,ifeventobject,'StateChanged','checked',1,0);
   end
   else begin
    emitevent(o1,ifeventobject,'StateChanged','checked',0,0);
   end;
  end
  else begin
   if isvaluewidget(w1) then begin             //slider, progress bar
    o1:= objectforwidget(w1);
    widgetvalue(w1,d1,d2,d3,d4);
    emitvaluechanged(o1,d3);
   end;
  end;
 end;
 if fnext <> nil then begin
  fnext.dochange(sender);
 end;
end;

procedure tatspiserver.dodbvaluechanged(const sender: iassistiveclientdata);
begin
 if fnext <> nil then begin
  fnext.dodbvaluechanged(sender);
 end;
end;

procedure tatspiserver.dodataentered(const sender: iassistiveclientdata);
begin
 if fnext <> nil then begin
  fnext.dodataentered(sender);
 end;
end;

procedure tatspiserver.docellevent(const sender: iassistiveclientgrid;
                                      const info: celleventinfoty);
var
 w: twidget;
 o1: tatspiobject;
begin
 if (fa11y <> nil) and (sender <> nil) and
           (info.eventkind = cek_focusedcellchanged) and
                                (sender.getassistivewidget() <> nil) then begin
  w:= twidget(sender.getassistivewidget());
  if gridcellvalid(w,info.newcell.row,info.newcell.col) then begin
   dbg('docellevent cell '+inttostr(info.newcell.col)+','+
                                               inttostr(info.newcell.row));
   o1:= objectforitem(w,info.newcell.row,info.newcell.col);
   if (o1 <> nil) and not o1.defunct() and (o1 <> flastcell) then begin
    if (flastcell <> nil) and not flastcell.defunct() then begin
     emitevent(flastcell,ifeventobject,'StateChanged','selected',0,0);
     emitevent(flastcell,ifeventobject,'StateChanged','focused',0,0);
    end;
    flastcell:= o1;
    emitevent(o1,ifeventobject,'StateChanged','selected',1,0);
    if w.focused then begin
     emitevent(o1,ifeventobject,'StateChanged','focused',1,0);
    end;
   end;
  end;
 end;
 if fnext <> nil then begin
  fnext.docellevent(sender,info);
 end;
end;

procedure tatspiserver.dogridbordertouched(const sender: iassistiveclientgrid;
                                       const adirection: graphicdirectionty);
begin
 if fnext <> nil then begin
  fnext.dogridbordertouched(sender,adirection);
 end;
end;

procedure tatspiserver.doeditcharenter(const sender: iassistiveclientedit;
                                                const achar: msestring);
var
 i1: int32;
begin
 if (achar <> '') and (sender <> nil) then begin
  i1:= sender.getassistivecaretindex();      //the text is inserted afterwards
  if i1 < 0 then begin
   i1:= 0;
  end;
  emittextchanged(objectforclient(sender),'insert',i1,length(achar),achar);
 end;
 if fnext <> nil then begin
  fnext.doeditcharenter(sender,achar);
 end;
end;

procedure tatspiserver.doeditchardelete(const sender: iassistiveclientedit;
                                                const achar: msestring);
var
 i1: int32;
begin
 if (achar <> '') and (sender <> nil) then begin
  i1:= sender.getassistivecaretindex();      //already deleted: caret at start
  if i1 < 0 then begin
   i1:= 0;
  end;
  emittextchanged(objectforclient(sender),'delete',i1,length(achar),achar);
 end;
 if fnext <> nil then begin
  fnext.doeditchardelete(sender,achar);
 end;
end;

procedure tatspiserver.doeditwithdrawn(const sender: iassistiveclientedit);
begin
 if fnext <> nil then begin
  fnext.doeditwithdrawn(sender);
 end;
end;

procedure tatspiserver.doeditindexmoved(const sender: iassistiveclientedit;
                                                const aindex: int32);
var
 o1: tatspiobject;
begin
 if (sender <> nil) and (sender.getassistivewidget() <> nil) then begin
  o1:= objectforwidget(twidget(sender.getassistivewidget()));
  emitevent(o1,ifeventobject,'TextCaretMoved','',aindex,0);
  if o1 <> nil then begin
   o1.checkselection();
  end;
 end;
 if fnext <> nil then begin
  fnext.doeditindexmoved(sender,aindex);
 end;
end;

procedure tatspiserver.doeditinputmodeset(const sender: iassistiveclientedit;
                                                const amode: editinputmodety);
begin
 if fnext <> nil then begin
  fnext.doeditinputmodeset(sender,amode);
 end;
end;

procedure tatspiserver.doedittextblock(const sender: iassistiveclientedit;
                    const amode: edittextblockmodety; const atext: msestring);
var
 i1: int32;
begin
 if (atext <> '') and (sender <> nil) then begin
  i1:= sender.getassistivecaretindex();
  case amode of
   etbm_delete: begin               //selection deleted, caret at its start
    if i1 < 0 then begin
     i1:= 0;
    end;
    emittextchanged(objectforclient(sender),'delete',i1,length(atext),atext);
   end;
   etbm_paste: begin                //inserted, caret behind the new text
    i1:= i1 - length(atext);
    if i1 < 0 then begin
     i1:= 0;
    end;
    emittextchanged(objectforclient(sender),'insert',i1,length(atext),atext);
   end;
   else;                            //copy: no change, cut: delete came before
  end;
 end;
 if fnext <> nil then begin
  fnext.doedittextblock(sender,amode,atext);
 end;
end;

procedure tatspiserver.donavigbordertouched(const sender: iassistiveclient;
                                       const adirection: graphicdirectionty);
begin
 if fnext <> nil then begin
  fnext.donavigbordertouched(sender,adirection);
 end;
end;

procedure tatspiserver.dotabordertouched(const sender: iassistiveclient;
                                                        const adown: boolean);
begin
 if fnext <> nil then begin
  fnext.dotabordertouched(sender,adown);
 end;
end;

procedure tatspiserver.doactionexecute(const sender: iassistiveclient;
                            const senderobj: tobject; const info: actioninfoty);
begin
 if fnext <> nil then begin
  fnext.doactionexecute(sender,senderobj,info);
 end;
end;

procedure tatspiserver.doitementer(const sender: iassistiveclient;
                            const items: shapeinfoarty; const aindex: integer);
var
 w: twidget;
 o1: tatspiobject;
begin
 if (fa11y <> nil) and (sender <> nil) and (aindex >= 0) and
                                (sender.getassistivewidget() <> nil) then begin
  w:= twidget(sender.getassistivewidget());
  //tab bars: ignore mouse hovering over inactive tabs
  if (w is tcustomtabbar) and (tcustomtabbar(w).activetab = aindex) then begin
   dbg('doitementer tab '+inttostr(aindex));
   o1:= objectforitem(w,aindex);
   if (o1 <> nil) and not o1.defunct() and (o1 <> flasttab) then begin
    if (flasttab <> nil) and not flasttab.defunct() then begin
     emitevent(flasttab,ifeventobject,'StateChanged','selected',0,0);
     emitevent(flasttab,ifeventobject,'StateChanged','focused',0,0);
    end;
    flasttab:= o1;
    emitevent(o1,ifeventobject,'StateChanged','selected',1,0);
    if w.focused then begin
     emitevent(o1,ifeventobject,'StateChanged','focused',1,0);
    end;
   end;
  end;
 end;
 if fnext <> nil then begin
  fnext.doitementer(sender,items,aindex);
 end;
end;

procedure tatspiserver.domenuactivated(const sender: iassistiveclientmenu);
begin
 dbg('domenuactivated');
 checkmenuchecked();
 if fnext <> nil then begin
  fnext.domenuactivated(sender);
 end;
end;

procedure tatspiserver.doitementer(const sender: iassistiveclientmenu;
                         const items: menucellinfoarty; const aindex: integer);
var
 w: twidget;
 o1: tatspiobject;
begin
 dbg('doitementer menu '+inttostr(aindex));
 checkmenuchecked();
 if (fa11y <> nil) and (sender <> nil) and (aindex >= 0) then begin
  w:= menuwidgetfor(sender);
  if w <> nil then begin
   o1:= objectforitem(w,aindex);
   if (o1 <> nil) and not o1.defunct() then begin
    if (flastmenuitem <> nil) and (flastmenuitem <> o1) and
                                      not flastmenuitem.defunct() then begin
     emitevent(flastmenuitem,ifeventobject,'StateChanged','selected',0,0);
     emitevent(flastmenuitem,ifeventobject,'StateChanged','focused',0,0);
    end;
    flastmenuitem:= o1;
    emitevent(o1,ifeventobject,'StateChanged','selected',1,0);
    emitevent(o1,ifeventobject,'StateChanged','focused',1,0);
   end;
  end;
 end;
 if fnext <> nil then begin
  fnext.doitementer(sender,items,aindex);
 end;
end;

procedure tatspiserver.dodatasetevent(const sender: iassistiveclient;
                const akind: assistivedbeventkindty;
                                  const adataset: pointer);
begin
 if fnext <> nil then begin
  fnext.dodatasetevent(sender,akind,adataset);
 end;
end;

//public interface

function atspienable(): boolean;
begin
 if server = nil then begin
  server:= tatspiserver.create();
 end;
 result:= server.start();
 if not result then begin
  lasterror:= server.flasterror;
 end;
end;

procedure atspidisable();
begin
 if server <> nil then begin
  server.stop();
 end;
end;

function atspienabled(): boolean;
begin
 result:= (server <> nil) and (server.service <> nil);
end;

function atspilasterror(): string;
begin
 result:= lasterror;
end;

type
 tatspiautostarter = class
  private
   ftimer: tsimpletimer;
   procedure dotimer(const sender: tobject);
  public
   constructor create();
   destructor destroy(); override;
 end;

var
 autostarter: tatspiautostarter;

constructor tatspiautostarter.create();
begin
 inherited;
 ftimer:= tsimpletimer.create(1000000,@dotimer,true,[to_single]);
end;

destructor tatspiautostarter.destroy();
begin
 ftimer.free();
 inherited;
end;

procedure tatspiautostarter.dotimer(const sender: tobject);
begin
 if atspienable() then begin
  dbg('autostart: AT-SPI enabled');
 end
 else begin
  writeln(stderr,'AT-SPI: '+atspilasterror());
 end;
end;

initialization
 if (getenvironmentvariable('MSEATSPI') <> '') and
                         (getenvironmentvariable('MSEATSPI') <> '0') then begin
  autostarter:= tatspiautostarter.create();     //start when the program runs
 end;

finalization
 autostarter.free();
 server.free();
 freeandnil(actiontimer);
 freeandnil(actionrunner);
end.
