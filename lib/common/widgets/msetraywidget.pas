{ MSEgui Copyright (c) 1999-2018 by Martin Schreiber

    See the file COPYING.MSE, included in this distribution,
    for details about the copyright.

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
}
unit msetraywidget;
{$ifdef FPC}{$mode objfpc}{$h+}{$endif}
{$ifndef mswindows}
 {$ifndef mse_no_dbus}
  {$define mse_usedbus}
 {$endif}
{$endif}
{$R-}{$Q-}
interface
uses
 msetypes,mseclasses,classes,mclasses,msesimplewidgets,mseguiglob,msebitmap,
 msegui,mseact,
 mseevent,mseglob,msegraphics,msestrings,msetimer,msemenus,msegraphutils
 {$ifdef mse_usedbus},msestatusnotifieritem,msedbusmenu{$endif};

 const
  trayoptionswidget = [ow_appinactivehint];

type
 traywidgetoptionty = (two_usedbus);
 traywidgetoptionsty = set of traywidgetoptionty;

 ttraywidget = class(teventwidget)
  private
   ficon: tmaskedbitmap;
   ficonchanging: integer;
   fimagelist: timagelist;
   fimagenum: integer;
   fmessageid: longword;
   ftimer: tsimpletimer;
   fcaption: msestring;
   foptions: traywidgetoptionsty;
   fondbusactivate: notifyeventty;
   fondbussecondaryactivate: notifyeventty;
   procedure seticon(const avalue: tmaskedbitmap);
   procedure setimagelist(const avalue: timagelist);
   procedure setimagenum(const avalue: integer);
   procedure setcaption(const avalue: msestring);
   procedure setoptions(const avalue: traywidgetoptionsty);
  protected
  {$ifdef mse_usedbus}
   fstatusnotifieritem: tstatusnotifieritem;
   function trydbus(): boolean;   //creates fstatusnotifieritem if a host exists
   function createdbusitem(): tstatusnotifieritem;
   procedure dbusbuildmenu(const sender: tdbusmenu;
                                      var aitems: dbusmenuitemarty);
   procedure dbusmenuclick(const sender: tdbusmenu;
                                      const aitem: dbusmenuitemty);
   procedure dbusdocontextmenu(const sender: tstatusnotifieritem;
                                               const apos: pointty);
   procedure dbusdoactivate(const sender: tstatusnotifieritem;
                                               const apos: pointty);
   procedure dbusdosecondaryactivate(const sender: tstatusnotifieritem;
                                               const apos: pointty);
  {$endif}
  {$ifdef mswindows}
   procedure showhint(const aid: int32; var info: hintinfoty); override;
  {$endif}
   procedure dotimer(const sender: tobject);
   procedure settrayhint;
   procedure sethint(const avalue: msestring); override;
   procedure dopaintforeground(const acanvas: tcanvas); override;
   procedure objectevent(const sender: tobject;
                            const event: objecteventty); override;
   procedure iconchanged(const sender: tobject);
  {$ifdef mse_usedbus}
   function hasdbus: boolean;
  {$endif}
   function dock: boolean; //true if OK
   procedure undock;
   procedure setvisible(const avalue: boolean); override;
   procedure loaded; override;
   procedure updatewindowinfo(var info: windowinfoty) override;
   procedure dopopup(var amenu: tpopupmenu;
                    var mouseinfo: mouseeventinfoty); override;

  public
   constructor create(aowner: tcomponent); override;
   destructor destroy; override;
   procedure showmessage(const amessage: msestring;
                                     const timeoutms: integer = 0);
   procedure showmessage(const amessage: msestring; const atitle: msestring;
                                     const timeoutms: integer = 0);
                              //for dbus org.freedesktop.Notifications
   procedure cancelmessage();
  {$ifdef mse_usedbus}
   procedure dbusmenuchanged();  //call if the popupmenu content was changed
  {$endif}
  published
   property icon: tmaskedbitmap read ficon write seticon;
   property imagelist: timagelist read fimagelist write setimagelist;
   property imagenum: integer read fimagenum write setimagenum default -1;
   property caption: msestring read fcaption write setcaption;
   property optionswidget default defaultoptionswidget + trayoptionswidget;
   property options: traywidgetoptionsty read foptions
                                          write setoptions default [];
   property ondbusactivate: notifyeventty read fondbusactivate write
                                                             fondbusactivate;
   property ondbussecondaryactivate: notifyeventty
                 read fondbussecondaryactivate write fondbussecondaryactivate;
 end;

implementation
uses
 mseguiintf,sysutils,msewidgets;

{ ttraywidget }

constructor ttraywidget.create(aowner: tcomponent);
begin
(*
 {$ifdef mse_usedbus}
 if not (csdesigning in componentstate) then begin
  fstatusnotifieritem:= tstatusnotifieritem.create();
  fstatusnotifieritem.oncontextmenu:= @dbusdocontextmenu;
 end;
 {$endif}
*)
 fimagenum:= -1;
 ficon:= tcenteredbitmap.create(bmk_rgb{false});
 ficon.onchange:= {$ifdef FPC}@{$endif}iconchanged;
 inherited;
 foptionswidget:= foptionswidget + trayoptionswidget;
end;

destructor ttraywidget.destroy;
begin
 visible:= false;
 undock();
 freeandnil(ftimer);
 ficon.free;
 inherited;
{$ifdef mse_usedbus}
 fstatusnotifieritem.free();
{$endif}
end;

procedure ttraywidget.setoptions(const avalue: traywidgetoptionsty);
begin
 if avalue <> foptions then begin
  foptions:= avalue;
 {$ifdef mse_usedbus}
  if two_usedbus in foptions then begin
   if fstatusnotifieritem = nil then begin
    fstatusnotifieritem:= createdbusitem();
   end;
  end
  else begin
   freeandnil(fstatusnotifieritem);
  end;
 {$endif}
 end;
end;

{$ifdef mse_usedbus}
function ttraywidget.trydbus(): boolean;
begin
 result:= hasdbus();
 if not result and (fstatusnotifieritem = nil) then begin
  fstatusnotifieritem:= createdbusitem();
  result:= hasdbus();
  if not result then begin
   freeandnil(fstatusnotifieritem); //no host, keep the old behaviour
  end;
 end;
end;
{$endif}

function ttraywidget.dock: boolean;
var
 bo1: boolean;
begin
 result:= true;
{$ifdef mse_usedbus}
 if hasdbus then begin
  exit; //nothing to do
 end;
{$endif}
 if (parentwidget <> nil) or (window.syscontainer <> sywi_tray) then begin
  bo1:= visible;
  visible:= false;
  parentwidget:= nil;
  try
   window.syscontainer:= sywi_tray;
  except
  {$ifdef mse_usedbus}
   if trydbus() then begin
    exit;      //no X11 tray (Wayland, GNOME): use the D-Bus tray instead
   end;
  {$endif}
   result:= false;
   exit;
  end;
  visible:= bo1;
 end;
end;

procedure ttraywidget.undock;
begin
 if ownswindow then begin
  window.syscontainer:= sywi_none;
 end;
end;

{$ifdef mse_usedbus}
procedure ttraywidget.dbusmenuchanged();
begin
 if fstatusnotifieritem <> nil then begin
  fstatusnotifieritem.menuchanged();
 end;
end;

function ttraywidget.hasdbus(): boolean;
begin
 result:= (fstatusnotifieritem <> nil) and
                                     fstatusnotifieritem.checkdesktop();
end;
{$endif}

procedure ttraywidget.setvisible(const avalue: boolean);
begin
{$ifdef mse_usedbus}
 if (componentstate * [csdesigning,csloading] = []) and
  (hasdbus and (avalue <> fstatusnotifieritem.active) or
    not hasdbus and (avalue <> visible)) then begin
{$else}
 if (componentstate * [csdesigning,csloading] = []) and
                                           (avalue <> visible) then begin
{$endif}
  if avalue then begin
   if dock() then begin
    setcaption(fcaption);
    iconchanged(nil);
    settrayhint;
   {$ifdef mse_usedbus}
    if hasdbus then begin
     fstatusnotifieritem.active:= true;
    end
    else begin
   {$endif}
     inherited;
   {$ifdef mse_usedbus}
    end;
   {$endif}
   end;
  end
  else begin
   cancelmessage();
   {$ifdef mse_usedbus}
    if hasdbus then begin
     fstatusnotifieritem.active:= false;
    end
    else begin
   {$endif}
     inherited;
   {$ifdef mse_usedbus}
    end;
   {$endif}
   undock();
  end;
 end
 else begin
  inherited;
 end;
end;

procedure ttraywidget.loaded;
begin
 if not(csdesigning in componentstate) and visible then begin
  visible:= false;
  inherited;
  if dock() then begin
   visible:= true;
  end;
 end
 else begin
  inherited;
 end;
end;

procedure ttraywidget.updatewindowinfo(var info: windowinfoty);
begin
 inherited;
 info.options:= info.options + [wo_embedded,wo_noframe];
end;

procedure ttraywidget.seticon(const avalue: tmaskedbitmap);
begin
 ficon.assign(avalue);
end;

procedure ttraywidget.settrayhint();
{$ifdef mse_usedbus}
var
 tt1: tooltipinfoty;
{$endif}
begin
{$ifdef mse_usedbus}
 if hasdbus then begin
  tt1.title:= stringtoutf8(hint);
  fstatusnotifieritem.settooltip(tt1);
 end
 else begin
{$endif}
  if ownswindow then begin
   gui_settrayhint(windowpo^,hint);
  end;
{$ifdef mse_usedbus}
 end;
{$endif}
end;

procedure ttraywidget.iconchanged(const sender: tobject);
var
 icon1,mask1: pixmapty;
 bmp1: tmaskedbitmap;
begin
 if not (csloading in componentstate) then begin
  if ficonchanging = 0 then begin
   inc(ficonchanging);
   bmp1:= tmaskedbitmap.create(bmk_rgb{false});
   try
    if (fimagelist = nil) or (fimagenum < 0) or
                         (fimagenum >= fimagelist.count) then begin
     bmp1.assign(ficon);
    end
    else begin
     bmp1.options:= fimagelist.options;
     fimagelist.getimage(fimagenum,bmp1);
    end;
    invalidate;
//    bmp1.colormask:= false;
   {$ifdef mse_usedbus}
    if hasdbus then begin
     fstatusnotifieritem.seticonpixmap(bmp1);
    end
    else begin
   {$endif}
     if ownswindow and not (csdesigning in componentstate) then begin
      getwindowicon(bmp1,icon1,mask1,true);
      gui_settrayicon(windowpo^,icon1,mask1);
     end;
   {$ifdef mse_usedbus}
    end;
   {$endif}
   finally
    dec(ficonchanging);
    bmp1.free;
   end;
  end;
 end;
end;

procedure ttraywidget.objectevent(const sender: tobject;
                                  const event: objecteventty);
begin
  // Restore the pristine, original framework lifecycle event mapping.
  inherited objectevent(sender, event);
end;

procedure ttraywidget.setimagelist(const avalue: timagelist);
begin
 setlinkedvar(avalue,tmsecomponent(fimagelist));
 iconchanged(nil);
end;

procedure ttraywidget.setimagenum(const avalue: integer);
begin
 if avalue <> fimagenum then begin
  fimagenum:= avalue;
  iconchanged(nil);
 end;
end;

procedure ttraywidget.dopaintforeground(const acanvas: tcanvas);
begin
 inherited;
 if (fimagelist <> nil) and (fimagenum >= 0) then begin
  fimagelist.paint(acanvas,fimagenum,innerclientrect,ficon.alignment);
 end
 else begin
  if not ficon.isempty then begin
   ficon.paint(acanvas,innerclientrect,ficon.alignment);
  end;
 end;
end;

procedure ttraywidget.sethint(const avalue: msestring);
begin
 inherited;
 if not (csloading in componentstate) then begin
  settrayhint;
 end;
end;

procedure ttraywidget.showmessage(const amessage: msestring;
                        const atitle: msestring; const timeoutms: integer = 0);
begin
{$ifdef mse_usedbus}
 if visible or hasdbus and fstatusnotifieritem.active then begin
{$else}
 if visible then begin
{$endif}
  cancelmessage;
  if amessage <> '' then begin
  {$ifdef mse_usedbus}
   if hasdbus then begin
    fstatusnotifieritem.showmessage(amessage,atitle,fmessageid,timeoutms);
   end
   else begin
  {$endif}
    gui_traymessage(windowpo^,amessage,fmessageid,timeoutms);
  {$ifdef mse_usedbus}
   end;
  {$endif}
   if timeoutms > 0 then begin
    ftimer:= tsimpletimer.create(timeoutms*1000,{$ifdef FPC}@{$endif}dotimer,
                true,[to_single]);
   end;
  end;
 end;
end;

procedure ttraywidget.showmessage(const amessage: msestring;
               const timeoutms: integer);
begin
 showmessage(amessage,'',timeoutms);
end;

procedure ttraywidget.cancelmessage;
begin
 if fmessageid <> 0 then begin
  freeandnil(ftimer);
 {$ifdef mse_usedbus}
  if hasdbus then begin
   fstatusnotifieritem.cancelmessage(fmessageid);
  end
  else begin
 {$endif}
   gui_canceltraymessage(windowpo^,fmessageid);
 {$ifdef mse_usedbus}
  end;
 {$endif}
  fmessageid:= 0;
 end;
end;
///

procedure ttraywidget.dotimer(const sender: tobject);
begin
  cancelmessage;
end;

procedure ttraywidget.dopopup(var amenu: tpopupmenu;
                              var mouseinfo: mouseeventinfoty);
begin

 {$ifdef mse_usedbus}
   if hasdbus then begin
    if (amenu <> nil) and (owner <> nil) and (owner is twidget) then begin
      amenu.show(twidget(owner), mouseinfo.pos); 
    end;
    exit;
  end;
 {$endif}

 {$ifdef mswindows}
 if ownswindow then begin
  gui_settrayhint(windowpo^,'');
  try
   inherited;
  finally
   gui_settrayhint(windowpo^,hint);
  end;
 end
 else begin
  inherited;
 end;
 {$else}
 inherited;
 {$endif}
 
end;

procedure ttraywidget.setcaption(const avalue: msestring);
begin
 fcaption:= avalue;
 if ownswindow then begin
  window.caption:= fcaption;
 end;
{$ifdef mse_usedbus}
 if hasdbus then begin
  fstatusnotifieritem.settitle(stringtoutf8ansi(avalue));
 end;
{$endif}
end;

{$ifdef mse_usedbus}
function ttraywidget.createdbusitem(): tstatusnotifieritem;
begin
 result:= tstatusnotifieritem.create();
 result.oncontextmenu:= @dbusdocontextmenu;
 result.onactivate:= @dbusdoactivate;
 result.onsecondaryactivate:= @dbusdosecondaryactivate;
 result.onmenubuild:= @dbusbuildmenu;
 result.onmenuclick:= @dbusmenuclick;
end;

procedure ttraywidget.dbusbuildmenu(const sender: tdbusmenu;
                                      var aitems: dbusmenuitemarty);

 procedure additems(const amenu: tmenuitems; const aparent: int32);
 var
  i1,n1: int32;
  m1: tmenuitem;
 begin
  for i1:= 0 to amenu.count-1 do begin
   m1:= amenu[i1];
   if m1.visible then begin
    n1:= length(aitems);
    setlength(aitems,n1+1);
    aitems[n1].caption:= m1.caption;
    aitems[n1].parent:= aparent;
    aitems[n1].separator:= mao_separator in m1.options;
    aitems[n1].enabled:= m1.enabled;
    aitems[n1].checkable:= m1.options * [mao_checkbox,mao_radiobutton] <> [];
    aitems[n1].radio:= mao_radiobutton in m1.options;
    aitems[n1].checked:= m1.checked;
    aitems[n1].data:= m1;
    if m1.count > 0 then begin
     additems(m1.submenu,n1+1);        //id of this item = n1+1
    end;
   end;
  end;
 end;

begin
 aitems:= nil;
 if (popupmenu <> nil) and (popupmenu.menu <> nil) then begin
  popupmenu.doupdate();
  additems(popupmenu.menu.submenu,0);
 end;
end;

procedure ttraywidget.dbusmenuclick(const sender: tdbusmenu;
                                      const aitem: dbusmenuitemty);
begin
 if aitem.data <> nil then begin
  tmenuitem(aitem.data).asyncexecute();   //runs in the main event loop
 end;
end;

procedure ttraywidget.dbusdocontextmenu(const sender: tstatusnotifieritem;
               const apos: pointty);
begin
 if popupmenu <> nil then begin
  popupmenu.show(nil,apos);
 end;
end;

procedure ttraywidget.dbusdoactivate(const sender: tstatusnotifieritem;
               const apos: pointty);
var
 info: mouseeventinfoty;
 m1: mouseeventty;
begin
 if canevent(tmethod(fondbusactivate)) then begin
  fondbusactivate(self);
 end
 else begin
  m1:= onmouseevent;       //old style: same as a left button release
  if canevent(tmethod(m1)) then begin
   fillchar(info,sizeof(info),0);
   info.eventkind:= ek_buttonrelease;
   info.button:= mb_left;
   info.pos:= apos;
   m1(self,info);
  end;
 end;
end;

procedure ttraywidget.dbusdosecondaryactivate(const sender: tstatusnotifieritem;
               const apos: pointty);
begin
 if canevent(tmethod(fondbussecondaryactivate)) then begin
  fondbussecondaryactivate(self);
 end;
end;
{$endif}

{$ifdef mswindows}
procedure ttraywidget.showhint(const aid: int32; var info: hintinfoty);
begin
 //dummy;
end;
{$endif}

end.
