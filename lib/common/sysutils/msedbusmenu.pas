 { MSEgui Copyright (c) 2026 by Martin Schreiber

    See the file COPYING.MSE, included in this distribution,
    for details about the copyright.

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
}
//
// for internal use in MSEgui only
//
{ Server side of the "com.canonical.dbusmenu" protocol. It is used by
  GNOME (appindicator extension), KDE Plasma and others in order to show the
  context menu of a StatusNotifierItem tray icon. The desktop asks for
  the menu layout and sends "clicked" events back.

  The menu content is not known here: the owner fills a flat item list in the
  onbuild event (parents before their children), the item id on the bus is
  the index in the list + 1, id 0 is the root. onclick is called with the
  item which was clicked. }
unit msedbusmenu;
{$ifdef FPC}{$mode objfpc}{$h+}{$endif}
{$R-}{$Q-}
interface
uses
 msetypes,msestrings,msectypes,msedbus,msedbusinterface;

type
 dbusmenuitemty = record
  caption: msestring;  //'&' hotkey markers are removed
  parent: int32;       //0 = root, otherwise the id (index+1) of the parent
  separator: boolean;
  enabled: boolean;
  checkable: boolean;
  radio: boolean;      //checkable and radio button
  checked: boolean;
  data: pointer;       //for the owner
 end;
 dbusmenuitemarty = array of dbusmenuitemty;

 tdbusmenu = class;
 dbusmenubuildeventty = procedure(const sender: tdbusmenu;
                                var aitems: dbusmenuitemarty) of object;
 dbusmenuclickeventty = procedure(const sender: tdbusmenu;
                                const aitem: dbusmenuitemty) of object;

 tdbusmenu = class(tdbusobject)
  private
   fitems: dbusmenuitemarty;
   frevision: card32;
   fonbuild: dbusmenubuildeventty;
   fonclick: dbusmenuclickeventty;
   function rebuild(): boolean;               //true if changed
   function validid(const aid: int32): boolean;
   function haschildren(const aid: int32): boolean;
   procedure appendprops(var it: dbusmessageiter; const aid: int32);
   procedure appendnode(var it: dbusmessageiter; const aid: int32;
                                                      const adepth: int32);
   procedure sendlayoutupdated();
   procedure doclick(const aid: int32);
   procedure h_propget(const amessage: pdbusmessage; const adata: pointer;
                                                        var ahandled: boolean);
   procedure h_propgetall(const amessage: pdbusmessage; const adata: pointer;
                                                        var ahandled: boolean);
   procedure h_getlayout(const amessage: pdbusmessage; const adata: pointer;
                                                        var ahandled: boolean);
   procedure h_getgroupproperties(const amessage: pdbusmessage;
                               const adata: pointer; var ahandled: boolean);
   procedure h_getproperty(const amessage: pdbusmessage; const adata: pointer;
                                                        var ahandled: boolean);
   procedure h_event(const amessage: pdbusmessage; const adata: pointer;
                                                        var ahandled: boolean);
   procedure h_eventgroup(const amessage: pdbusmessage; const adata: pointer;
                                                        var ahandled: boolean);
   procedure h_abouttoshow(const amessage: pdbusmessage; const adata: pointer;
                                                        var ahandled: boolean);
   procedure h_abouttoshowgroup(const amessage: pdbusmessage;
                               const adata: pointer; var ahandled: boolean);
  protected
   function getintrospectitems(): string; override;
   function getpath(): string; override;
   function getpropintf(): string; override;
   procedure registeritems(const sender: idbusservice); override;
  public
   constructor create(const aservice: tdbusservice);
   function menuobjectpath(): string;   //for the SNI "Menu" property
   procedure update();    //call after the menu content has been changed
   property onbuild: dbusmenubuildeventty read fonbuild write fonbuild;
   property onclick: dbusmenuclickeventty read fonclick write fonclick;
 end;

implementation
uses
 sysutils;

type
 treply = record
  msg: pdbusmessage;
  iter: dbusmessageiter;
 end;
 idarty = array of int32;

const
 ifmenu = 'com.canonical.dbusmenu';
 ifprops = 'org.freedesktop.DBus.Properties';
 menupath = 'MenuBar';
 menuversion = 3;

 datadef =
'<interface name="com.canonical.dbusmenu">'+lineend+
'  <property name="Version" type="u" access="read"/>'+lineend+
'  <property name="TextDirection" type="s" access="read"/>'+lineend+
'  <property name="Status" type="s" access="read"/>'+lineend+
'  <property name="IconThemePath" type="as" access="read"/>'+lineend+
'  <method name="GetLayout">'+lineend+
'    <arg type="i" name="parentId" direction="in"/>'+lineend+
'    <arg type="i" name="recursionDepth" direction="in"/>'+lineend+
'    <arg type="as" name="propertyNames" direction="in"/>'+lineend+
'    <arg type="u" name="revision" direction="out"/>'+lineend+
'    <arg type="(ia{sv}av)" name="layout" direction="out"/>'+lineend+
'  </method>'+lineend+
'  <method name="GetGroupProperties">'+lineend+
'    <arg type="ai" name="ids" direction="in"/>'+lineend+
'    <arg type="as" name="propertyNames" direction="in"/>'+lineend+
'    <arg type="a(ia{sv})" name="properties" direction="out"/>'+lineend+
'  </method>'+lineend+
'  <method name="GetProperty">'+lineend+
'    <arg type="i" name="id" direction="in"/>'+lineend+
'    <arg type="s" name="name" direction="in"/>'+lineend+
'    <arg type="v" name="value" direction="out"/>'+lineend+
'  </method>'+lineend+
'  <method name="Event">'+lineend+
'    <arg type="i" name="id" direction="in"/>'+lineend+
'    <arg type="s" name="eventId" direction="in"/>'+lineend+
'    <arg type="v" name="data" direction="in"/>'+lineend+
'    <arg type="u" name="timestamp" direction="in"/>'+lineend+
'  </method>'+lineend+
'  <method name="EventGroup">'+lineend+
'    <arg type="a(isvu)" name="events" direction="in"/>'+lineend+
'    <arg type="ai" name="idErrors" direction="out"/>'+lineend+
'  </method>'+lineend+
'  <method name="AboutToShow">'+lineend+
'    <arg type="i" name="id" direction="in"/>'+lineend+
'    <arg type="b" name="needUpdate" direction="out"/>'+lineend+
'  </method>'+lineend+
'  <method name="AboutToShowGroup">'+lineend+
'    <arg type="ai" name="ids" direction="in"/>'+lineend+
'    <arg type="ai" name="updatesNeeded" direction="out"/>'+lineend+
'    <arg type="ai" name="idErrors" direction="out"/>'+lineend+
'  </method>'+lineend+
'  <signal name="ItemsPropertiesUpdated">'+lineend+
'    <arg type="a(ia{sv})" name="updatedProps" direction="out"/>'+lineend+
'    <arg type="a(ias)" name="removedProps" direction="out"/>'+lineend+
'  </signal>'+lineend+
'  <signal name="LayoutUpdated">'+lineend+
'    <arg type="u" name="revision" direction="out"/>'+lineend+
'    <arg type="i" name="parent" direction="out"/>'+lineend+
'  </signal>'+lineend+
'  <signal name="ItemActivationRequested">'+lineend+
'    <arg type="i" name="id" direction="out"/>'+lineend+
'    <arg type="u" name="timestamp" direction="out"/>'+lineend+
'  </signal>'+lineend+
'</interface>'+lineend;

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

procedure appendemptyintarray(var it: dbusmessageiter);
var
 sub: dbusmessageiter;
begin
 dbus_message_iter_open_container(@it,DBUS_TYPE_ARRAY,pcchar('i'),@sub);
 dbus_message_iter_close_container(@it,@sub);
end;

//entries of a{sv}

procedure addpropstring(var arr: dbusmessageiter; const aname: string;
                                                       const avalue: string);
var
 ent,vr: dbusmessageiter;
begin
 dbus_message_iter_open_container(@arr,DBUS_TYPE_DICT_ENTRY,nil,@ent);
 appendstring(ent,aname);
 dbus_message_iter_open_container(@ent,DBUS_TYPE_VARIANT,pcchar('s'),@vr);
 appendstring(vr,avalue);
 dbus_message_iter_close_container(@ent,@vr);
 dbus_message_iter_close_container(@arr,@ent);
end;

procedure addpropbool(var arr: dbusmessageiter; const aname: string;
                                                       const avalue: boolean);
var
 ent,vr: dbusmessageiter;
begin
 dbus_message_iter_open_container(@arr,DBUS_TYPE_DICT_ENTRY,nil,@ent);
 appendstring(ent,aname);
 dbus_message_iter_open_container(@ent,DBUS_TYPE_VARIANT,pcchar('b'),@vr);
 appendbool(vr,avalue);
 dbus_message_iter_close_container(@ent,@vr);
 dbus_message_iter_close_container(@arr,@ent);
end;

procedure addpropint(var arr: dbusmessageiter; const aname: string;
                                                       const avalue: int32);
var
 ent,vr: dbusmessageiter;
begin
 dbus_message_iter_open_container(@arr,DBUS_TYPE_DICT_ENTRY,nil,@ent);
 appendstring(ent,aname);
 dbus_message_iter_open_container(@ent,DBUS_TYPE_VARIANT,pcchar('i'),@vr);
 appendint(vr,avalue);
 dbus_message_iter_close_container(@ent,@vr);
 dbus_message_iter_close_container(@arr,@ent);
end;

procedure addpropuint(var arr: dbusmessageiter; const aname: string;
                                                       const avalue: card32);
var
 ent,vr: dbusmessageiter;
begin
 dbus_message_iter_open_container(@arr,DBUS_TYPE_DICT_ENTRY,nil,@ent);
 appendstring(ent,aname);
 dbus_message_iter_open_container(@ent,DBUS_TYPE_VARIANT,pcchar('u'),@vr);
 appenduint(vr,avalue);
 dbus_message_iter_close_container(@ent,@vr);
 dbus_message_iter_close_container(@arr,@ent);
end;

procedure addpropemptystringarray(var arr: dbusmessageiter;
                                                      const aname: string);
var
 ent,vr,sub: dbusmessageiter;
begin
 dbus_message_iter_open_container(@arr,DBUS_TYPE_DICT_ENTRY,nil,@ent);
 appendstring(ent,aname);
 dbus_message_iter_open_container(@ent,DBUS_TYPE_VARIANT,pcchar('as'),@vr);
 dbus_message_iter_open_container(@vr,DBUS_TYPE_ARRAY,pcchar('s'),@sub);
 dbus_message_iter_close_container(@vr,@sub);
 dbus_message_iter_close_container(@ent,@vr);
 dbus_message_iter_close_container(@arr,@ent);
end;

function argint(const amessage: pdbusmessage; const aindex: int32;
                                                    out avalue: int32): boolean;
var
 it: dbusmessageiter;
 i1: int32;
begin
 result:= false;
 avalue:= 0;
 if dbus_message_iter_init(amessage,@it) <> 0 then begin
  for i1:= 1 to aindex do begin
   if dbus_message_iter_next(@it) = 0 then begin
    exit;
   end;
  end;
  if (dbus_message_iter_get_arg_type(@it) = DBUS_TYPE_INT32) or
        (dbus_message_iter_get_arg_type(@it) = DBUS_TYPE_UINT32) then begin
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

procedure readintarray(const amessage: pdbusmessage; out ids: idarty);
var
 it,arr: dbusmessageiter;
 i1: int32;
begin
 ids:= nil;
 if dbus_message_iter_init(amessage,@it) <> 0 then begin
  if dbus_message_iter_get_arg_type(@it) = DBUS_TYPE_ARRAY then begin
   dbus_message_iter_recurse(@it,@arr);
   while dbus_message_iter_get_arg_type(@arr) = DBUS_TYPE_INT32 do begin
    i1:= 0;
    dbus_message_iter_get_basic(@arr,@i1);
    setlength(ids,length(ids)+1);
    ids[high(ids)]:= i1;
    if dbus_message_iter_next(@arr) = 0 then begin
     break;
    end;
   end;
  end;
 end;
end;

function menulabel(const acaption: msestring): string;
var
 i1: int32;
 s1: msestring;
begin
 s1:= '';
 i1:= 1;
 while i1 <= length(acaption) do begin    //'&&' -> '&', '&' removed
  if acaption[i1] = '&' then begin
   if (i1 < length(acaption)) and (acaption[i1+1] = '&') then begin
    s1:= s1+'&';
    inc(i1);
   end;
  end
  else begin
   s1:= s1+acaption[i1];
  end;
  inc(i1);
 end;
 result:= stringreplace(stringtoutf8ansi(s1),'_','__',[rfreplaceall]);
                                   //single '_' marks a mnemonic
end;

{ tdbusmenu }

constructor tdbusmenu.create(const aservice: tdbusservice);
begin
 frevision:= 1;
 inherited create(aservice);
end;

function tdbusmenu.getpath(): string;
begin
 result:= menupath;
end;

function tdbusmenu.getpropintf(): string;
begin
 result:= ifmenu;
end;

function tdbusmenu.getintrospectitems(): string;
begin
 result:= inherited getintrospectitems()+datadef;
end;

procedure tdbusmenu.registeritems(const sender: idbusservice);
begin
 sender.registermethodhandler(
        'org.freedesktop.DBus.Introspectable','Introspect',[],@introspect,nil);
 sender.registermethodhandlersig(ifprops,'Get','ss',@h_propget,nil);
 sender.registermethodhandlersig(ifprops,'GetAll','s',@h_propgetall,nil);
 sender.registermethodhandlersig(ifmenu,'GetLayout','iias',@h_getlayout,nil);
 sender.registermethodhandlersig(ifmenu,'GetGroupProperties','aias',
                                                  @h_getgroupproperties,nil);
 sender.registermethodhandlersig(ifmenu,'GetProperty','is',
                                                  @h_getproperty,nil);
 sender.registermethodhandlersig(ifmenu,'Event','isvu',@h_event,nil);
 sender.registermethodhandlersig(ifmenu,'EventGroup','a(isvu)',
                                                  @h_eventgroup,nil);
 sender.registermethodhandlersig(ifmenu,'AboutToShow','i',
                                                  @h_abouttoshow,nil);
 sender.registermethodhandlersig(ifmenu,'AboutToShowGroup','ai',
                                                  @h_abouttoshowgroup,nil);
end;

function tdbusmenu.rebuild(): boolean;
var
 a: dbusmenuitemarty;
 i1: int32;
begin
 a:= nil;
 if assigned(fonbuild) then begin
  fonbuild(self,a);
 end;
 result:= length(a) <> length(fitems);
 if not result then begin
  for i1:= 0 to high(a) do begin
   if (a[i1].caption <> fitems[i1].caption) or
      (a[i1].parent <> fitems[i1].parent) or
      (a[i1].separator <> fitems[i1].separator) or
      (a[i1].enabled <> fitems[i1].enabled) or
      (a[i1].checkable <> fitems[i1].checkable) or
      (a[i1].radio <> fitems[i1].radio) or
      (a[i1].checked <> fitems[i1].checked) then begin
    result:= true;
    break;
   end;
  end;
 end;
 fitems:= a;
end;

function tdbusmenu.validid(const aid: int32): boolean;
begin
 result:= (aid >= 1) and (aid <= length(fitems));
end;

function tdbusmenu.haschildren(const aid: int32): boolean;
var
 i1: int32;
begin
 result:= false;
 for i1:= 0 to high(fitems) do begin
  if fitems[i1].parent = aid then begin
   result:= true;
   break;
  end;
 end;
end;

procedure tdbusmenu.sendlayoutupdated();
var
 m: pdbusmessage;
 it: dbusmessageiter;
begin
 if (fservice <> nil) and fservice.connected then begin
  m:= dbus_message_new_signal(pcchar(rootpath()),pcchar(ifmenu),
                                                  pcchar('LayoutUpdated'));
  if m <> nil then begin
   dbus_message_iter_init_append(m,@it);
   appenduint(it,frevision);
   appendint(it,0);
   fservice.dbussend(m);
   dbus_message_unref(m);
  end;
 end;
end;

function tdbusmenu.menuobjectpath(): string;
begin
 result:= rootpath();
end;

procedure tdbusmenu.update();
begin
 if rebuild() then begin
  inc(frevision);
  sendlayoutupdated();
 end;
end;

procedure tdbusmenu.doclick(const aid: int32);
begin
 rebuild();
 if validid(aid) and assigned(fonclick) and
        not fitems[aid-1].separator and fitems[aid-1].enabled then begin
  fonclick(self,fitems[aid-1]);
  update();               //checked state could have changed
 end;
end;

procedure tdbusmenu.appendprops(var it: dbusmessageiter; const aid: int32);
var
 arr: dbusmessageiter;
begin
 dbus_message_iter_open_container(@it,DBUS_TYPE_ARRAY,pcchar('{sv}'),@arr);
 if aid = 0 then begin
  addpropstring(arr,'children-display','submenu');
 end
 else begin
  with fitems[aid-1] do begin
   if separator then begin
    addpropstring(arr,'type','separator');
   end
   else begin
    addpropstring(arr,'label',menulabel(caption));
    if not enabled then begin
     addpropbool(arr,'enabled',false);
    end;
    if checkable then begin
     if radio then begin
      addpropstring(arr,'toggle-type','radio');
     end
     else begin
      addpropstring(arr,'toggle-type','checkmark');
     end;
     if checked then begin
      addpropint(arr,'toggle-state',1);
     end
     else begin
      addpropint(arr,'toggle-state',0);
     end;
    end;
    if haschildren(aid) then begin
     addpropstring(arr,'children-display','submenu');
    end;
   end;
  end;
 end;
 dbus_message_iter_close_container(@it,@arr);
end;

procedure tdbusmenu.appendnode(var it: dbusmessageiter; const aid: int32;
                                                      const adepth: int32);
                      //(ia{sv}av), adepth < 0: all levels
var
 st,arr,vr: dbusmessageiter;
 i1: int32;
begin
 dbus_message_iter_open_container(@it,DBUS_TYPE_STRUCT,nil,@st);
 appendint(st,aid);
 appendprops(st,aid);
 dbus_message_iter_open_container(@st,DBUS_TYPE_ARRAY,pcchar('v'),@arr);
 if adepth <> 0 then begin
  for i1:= 0 to high(fitems) do begin
   if fitems[i1].parent = aid then begin
    dbus_message_iter_open_container(@arr,DBUS_TYPE_VARIANT,
                                           pcchar('(ia{sv}av)'),@vr);
    appendnode(vr,i1+1,adepth-1);
    dbus_message_iter_close_container(@arr,@vr);
   end;
  end;
 end;
 dbus_message_iter_close_container(@st,@arr);
 dbus_message_iter_close_container(@it,@st);
end;

//handlers

procedure tdbusmenu.h_propget(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 vr,sub: dbusmessageiter;
 name1: string;
begin
 ahandled:= true;
 name1:= argstring(amessage,1);
 if argstring(amessage,0) <> ifmenu then begin
  fservice.dbuserror(amessage,'org.freedesktop.DBus.Error.UnknownInterface',
                                                         'Unknown interface');
  exit;
 end;
 if not newreply(amessage,r) then begin
  exit;
 end;
 if name1 = 'Version' then begin
  dbus_message_iter_open_container(@r.iter,DBUS_TYPE_VARIANT,pcchar('u'),@vr);
  appenduint(vr,menuversion);
  dbus_message_iter_close_container(@r.iter,@vr);
 end
 else begin
  if name1 = 'TextDirection' then begin
   dbus_message_iter_open_container(@r.iter,DBUS_TYPE_VARIANT,
                                                           pcchar('s'),@vr);
   appendstring(vr,'ltr');
   dbus_message_iter_close_container(@r.iter,@vr);
  end
  else begin
   if name1 = 'Status' then begin
    dbus_message_iter_open_container(@r.iter,DBUS_TYPE_VARIANT,
                                                           pcchar('s'),@vr);
    appendstring(vr,'normal');
    dbus_message_iter_close_container(@r.iter,@vr);
   end
   else begin
    if name1 = 'IconThemePath' then begin
     dbus_message_iter_open_container(@r.iter,DBUS_TYPE_VARIANT,
                                                          pcchar('as'),@vr);
     dbus_message_iter_open_container(@vr,DBUS_TYPE_ARRAY,pcchar('s'),@sub);
     dbus_message_iter_close_container(@vr,@sub);
     dbus_message_iter_close_container(@r.iter,@vr);
    end
    else begin
     dbus_message_unref(r.msg);
     r.msg:= nil;
     fservice.dbuserror(amessage,
                      'org.freedesktop.DBus.Error.UnknownProperty',
                                                         'Unknown property');
     exit;
    end;
   end;
  end;
 end;
 sendreply(fservice,r);
end;

procedure tdbusmenu.h_propgetall(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 arr: dbusmessageiter;
begin
 ahandled:= true;
 if newreply(amessage,r) then begin
  dbus_message_iter_open_container(@r.iter,DBUS_TYPE_ARRAY,pcchar('{sv}'),@arr);
  if argstring(amessage,0) = ifmenu then begin
   addpropuint(arr,'Version',menuversion);
   addpropstring(arr,'TextDirection','ltr');
   addpropstring(arr,'Status','normal');
   addpropemptystringarray(arr,'IconThemePath');
  end;
  dbus_message_iter_close_container(@r.iter,@arr);
  sendreply(fservice,r);
 end;
end;

procedure tdbusmenu.h_getlayout(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 parentid,depth: int32;
begin
 ahandled:= true;
 argint(amessage,0,parentid);
 argint(amessage,1,depth);
 rebuild();
 if not ((parentid = 0) or validid(parentid)) then begin
  fservice.dbuserror(amessage,'org.freedesktop.DBus.Error.InvalidArgs',
                                                         'Invalid parent id');
  exit;
 end;
 if newreply(amessage,r) then begin
  appenduint(r.iter,frevision);
  appendnode(r.iter,parentid,depth);
  sendreply(fservice,r);
 end;
end;

procedure tdbusmenu.h_getgroupproperties(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 arr,st: dbusmessageiter;
 ids: idarty;
 i1: int32;

 procedure addid(const aid: int32);
 begin
  dbus_message_iter_open_container(@arr,DBUS_TYPE_STRUCT,nil,@st);
  appendint(st,aid);
  appendprops(st,aid);
  dbus_message_iter_close_container(@arr,@st);
 end;

begin
 ahandled:= true;
 rebuild();
 readintarray(amessage,ids);
 if newreply(amessage,r) then begin
  dbus_message_iter_open_container(@r.iter,DBUS_TYPE_ARRAY,
                                                   pcchar('(ia{sv})'),@arr);
  if length(ids) = 0 then begin                  //all items
   addid(0);
   for i1:= 1 to length(fitems) do begin
    addid(i1);
   end;
  end
  else begin
   for i1:= 0 to high(ids) do begin
    if (ids[i1] = 0) or validid(ids[i1]) then begin
     addid(ids[i1]);
    end;
   end;
  end;
  dbus_message_iter_close_container(@r.iter,@arr);
  sendreply(fservice,r);
 end;
end;

procedure tdbusmenu.h_getproperty(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 vr: dbusmessageiter;
 id1: int32;
 name1: string;
begin
 ahandled:= true;
 argint(amessage,0,id1);
 name1:= argstring(amessage,1);
 rebuild();
 if not validid(id1) then begin
  fservice.dbuserror(amessage,'org.freedesktop.DBus.Error.InvalidArgs',
                                                         'Invalid id');
  exit;
 end;
 if name1 = 'label' then begin
  if newreply(amessage,r) then begin
   dbus_message_iter_open_container(@r.iter,DBUS_TYPE_VARIANT,
                                                          pcchar('s'),@vr);
   appendstring(vr,menulabel(fitems[id1-1].caption));
   dbus_message_iter_close_container(@r.iter,@vr);
   sendreply(fservice,r);
  end;
 end
 else begin
  if name1 = 'enabled' then begin
   if newreply(amessage,r) then begin
    dbus_message_iter_open_container(@r.iter,DBUS_TYPE_VARIANT,
                                                          pcchar('b'),@vr);
    appendbool(vr,fitems[id1-1].enabled);
    dbus_message_iter_close_container(@r.iter,@vr);
    sendreply(fservice,r);
   end;
  end
  else begin
   fservice.dbuserror(amessage,'org.freedesktop.DBus.Error.InvalidArgs',
                                                       'Unknown property');
  end;
 end;
end;

procedure tdbusmenu.h_event(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 id1: int32;
 event1: string;
begin
 ahandled:= true;
 argint(amessage,0,id1);
 event1:= argstring(amessage,1);
 if newreply(amessage,r) then begin             //empty reply first
  sendreply(fservice,r);
 end;
 if event1 = 'clicked' then begin
  doclick(id1);
 end;
end;

procedure tdbusmenu.h_eventgroup(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 it,arr,st: dbusmessageiter;
 i1: int32;
 pc: pcchar;
 clicks: idarty;
begin
 ahandled:= true;
 clicks:= nil;
 if dbus_message_iter_init(amessage,@it) <> 0 then begin
  if dbus_message_iter_get_arg_type(@it) = DBUS_TYPE_ARRAY then begin
   dbus_message_iter_recurse(@it,@arr);
   while dbus_message_iter_get_arg_type(@arr) = DBUS_TYPE_STRUCT do begin
    dbus_message_iter_recurse(@arr,@st);
    i1:= 0;
    dbus_message_iter_get_basic(@st,@i1);
    if dbus_message_iter_next(@st) <> 0 then begin
     pc:= nil;
     dbus_message_iter_get_basic(@st,@pc);
     if (pc <> nil) and (string(pchar(pc)) = 'clicked') then begin
      setlength(clicks,length(clicks)+1);
      clicks[high(clicks)]:= i1;
     end;
    end;
    if dbus_message_iter_next(@arr) = 0 then begin
     break;
    end;
   end;
  end;
 end;
 if newreply(amessage,r) then begin             //ai idErrors, empty
  appendemptyintarray(r.iter);
  sendreply(fservice,r);
 end;
 for i1:= 0 to high(clicks) do begin
  doclick(clicks[i1]);
 end;
end;

procedure tdbusmenu.h_abouttoshow(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
 bo1: boolean;
begin
 ahandled:= true;
 bo1:= rebuild();
 if bo1 then begin
  inc(frevision);
 end;
 if newreply(amessage,r) then begin
  appendbool(r.iter,bo1);                     //needUpdate
  sendreply(fservice,r);
 end;
end;

procedure tdbusmenu.h_abouttoshowgroup(const amessage: pdbusmessage;
                       const adata: pointer; var ahandled: boolean);
var
 r: treply;
begin
 ahandled:= true;
 if rebuild() then begin
  inc(frevision);
 end;
 if newreply(amessage,r) then begin
  appendemptyintarray(r.iter);                //updatesNeeded
  appendemptyintarray(r.iter);                //idErrors
  sendreply(fservice,r);
 end;
end;

end.
