{ AT-SPI test program for mseatspi.pas.
  Shows a window with a main menu, a label, a button, an edit field, two
  check boxes, a tab bar, a string grid, a slider, a progress bar and an
  "Advance progress" button and publishes them on the accessibility bus.
  Start Orca (orca &) and then, in the directory of the program:
  ./atspitest > /tmp/atspitest.log 2>&1
  (NOATSPI=1 ./atspitest runs without AT-SPI.)
  Things to try: type in the edit field, move with the arrow keys and with
  Ctrl+arrow, select with Shift+arrow; toggle a check box with the space key;
  F10 for the menus; Tab to the tab bar and the grid (arrow keys); Tab to the
  slider (Up/Down keys); press "Advance progress" (wait 10 s between presses,
  Orca limits the progress bar speech); "Message box", "Yes/No" and "Modal form"
  open dialogs. }
program atspitest;
{$ifdef FPC}{$mode objfpc}{$h+}{$endif}
uses
 {$ifdef FPC}{$ifdef unix}cthreads,{$endif}{$endif}
 classes,msegui,mseforms,msetypes,msestrings,msetimer,msesimplewidgets,
 msedataedits,msegraphedits,msemenus,mseact,msetabs,msegrids,mseeditglob,
 msewidgets,mseglob,
 {$ifdef unix}mseatspi,{$endif}
 {$ifdef mswindows}msemsaa,{$endif}
 sysutils;

var
 sdldebug: boolean = true;
 fo: tmainform;
 lab: tlabel;
 but,advbut,msgbut,askbut,formbut: tbutton;
 ed: tstringedit;
 cb1,cb2: tbooleanedit;
 mm: tmainmenu;
 tb: ttabbar;
 sg: tstringgrid;
 sl: tslider;
 pb: tprogressbar;

procedure say(const atext: string);
begin
 if sdldebug then begin
  writeln(atext);
  flush(output);
 end;
end;

type
 ttester = class
  private
   ftimer: tsimpletimer;
   procedure dotimer(const sender: tobject);
  public
   procedure doexec(const sender: tobject);
   procedure doexit(const sender: tobject);
   procedure doadvance(const sender: tobject);
   procedure domessage(const sender: tobject);
   procedure doask(const sender: tobject);
   procedure doform(const sender: tobject);
   procedure start();
 end;

var
 tester: ttester;

procedure ttester.start();
begin
 ftimer:= tsimpletimer.create(300000,@dotimer,true,[to_single]);
end;

procedure ttester.doexec(const sender: tobject);
begin
 say('button executed');
end;

procedure ttester.doexit(const sender: tobject);
begin
 say('exit menu item executed');
 application.terminate();
end;

procedure ttester.doadvance(const sender: tobject);
begin
 if pb.value >= 0.95 then begin
  pb.value:= 0;
 end
 else begin
  pb.value:= pb.value + 0.1;
 end;
 say('progress advanced');
end;

procedure ttester.domessage(const sender: tobject);
begin
 say('message box opened');
 showmessage('This is a test message. Press OK to close it.','Test message');
 say('message box closed');
end;

procedure ttester.doask(const sender: tobject);
begin
 say('yes/no opened');
 if askyesno('Do you like accessibility?','Question') then begin
  say('yes/no answered yes');
 end
 else begin
  say('yes/no answered no');
 end;
end;

procedure ttester.doform(const sender: tobject);
var
 df: tmseform;
 dl: tlabel;
 de: tstringedit;
 dok,dcancel: tbutton;
begin
 say('modal form opened');
 df:= tmseform.create(nil);
 try
  df.caption:= 'Test dialog';
  df.bounds_cx:= 320;
  df.bounds_cy:= 140;
  dl:= tlabel.create(df);
  dl.parentwidget:= df;
  dl.caption:= 'Your name:';
  dl.bounds_x:= 10;
  dl.bounds_y:= 10;
  dl.bounds_cx:= 120;
  dl.bounds_cy:= 24;
  de:= tstringedit.create(df);
  de.parentwidget:= df;
  de.value:= 'Anna';
  de.bounds_x:= 10;
  de.bounds_y:= 40;
  de.bounds_cx:= 290;
  de.bounds_cy:= 24;
  dok:= tbutton.create(df);
  dok.parentwidget:= df;
  dok.caption:= 'OK';
  dok.modalresult:= mr_ok;
  dok.bounds_x:= 10;
  dok.bounds_y:= 90;
  dok.bounds_cx:= 90;
  dok.bounds_cy:= 28;
  dcancel:= tbutton.create(df);
  dcancel.parentwidget:= df;
  dcancel.caption:= 'Cancel';
  dcancel.modalresult:= mr_cancel;
  dcancel.bounds_x:= 110;
  dcancel.bounds_y:= 90;
  dcancel.bounds_cx:= 90;
  dcancel.bounds_cy:= 28;
  df.show(true);                //modal
 finally
  df.free();
 end;
 say('modal form closed');
end;

procedure ttester.dotimer(const sender: tobject);
begin
{$ifdef unix}
 if getenvironmentvariable('NOATSPI') <> '' then begin
  say('AT-SPI not started (NOATSPI)');
  exit;
 end;
 if atspienable() then begin
  say('AT-SPI enabled');
 end
 else begin
  say('AT-SPI failed: '+atspilasterror());
 end;
{$endif}
{$ifdef mswindows}
 if msaaenabled() then begin
  say('MSAA enabled');
 end
 else begin
  say('MSAA not enabled (MSEMSAA=0?)');
 end;
{$endif}
end;

begin
{$ifdef unix}
 atspidebug:= sdldebug;
{$endif}
{$ifdef mswindows}
 msaadebug:= sdldebug;
{$endif}
 say('1 start');
 tester:= ttester.create();         //the timer is started after the show
 application.createform(tmainform,fo);
 say('1a form created');
 fo.caption:= 'atspitest';
 fo.bounds_cx:= 400;
 fo.bounds_cy:= 500;
 lab:= tlabel.create(fo);
 lab.parentwidget:= fo;
 lab.caption:= 'Hello from MSEgui';
 lab.bounds_x:= 10;
 lab.bounds_y:= 10;
 lab.bounds_cx:= 200;
 lab.bounds_cy:= 24;
 but:= tbutton.create(fo);
 but.parentwidget:= fo;
 but.caption:= 'Press me';
 but.bounds_x:= 10;
 but.bounds_y:= 50;
 but.bounds_cx:= 120;
 but.bounds_cy:= 28;
 but.onexecute:= @tester.doexec;
 say('1b button created');
 ed:= tstringedit.create(fo);
 ed.parentwidget:= fo;
 ed.value:= 'Some text';
 ed.bounds_x:= 10;
 ed.bounds_y:= 100;
 ed.bounds_cx:= 250;
 ed.bounds_cy:= 24;
 cb1:= tbooleanedit.create(fo);
 cb1.parentwidget:= fo;
 say('1c creating check boxes');
 cb1.createframe();
 cb1.frame.caption:= 'Check me';
 cb1.bounds_x:= 10;
 cb1.bounds_y:= 140;
 cb1.bounds_cx:= 200;
 cb1.bounds_cy:= 24;
 cb2:= tbooleanedit.create(fo);
 cb2.parentwidget:= fo;
 cb2.createframe();
 cb2.frame.caption:= 'Second option';
 cb2.value:= true;
 cb2.bounds_x:= 10;
 cb2.bounds_y:= 180;
 cb2.bounds_cx:= 200;
 cb2.bounds_cy:= 24;
 tb:= ttabbar.create(fo);
 tb.parentwidget:= fo;
 tb.optionswidget:= defaultoptionswidget;     //allow focus
 tb.bounds_x:= 10;
 tb.bounds_y:= 220;
 tb.bounds_cx:= 300;
 tb.bounds_cy:= 26;
 tb.tabs.additems(['One','Two','Three','Four']);
 tb.tabs[3].state:= [ts_disabled];
 sg:= tstringgrid.create(fo);
 sg.parentwidget:= fo;
 sg.bounds_x:= 10;
 sg.bounds_y:= 255;
 sg.bounds_cx:= 300;
 sg.bounds_cy:= 100;
 sg.datacols.count:= 3;
 sg.rowcount:= 3;
 sg.fixrows.count:= 1;
 sg.fixrows[-1].captions.count:= 3;
 sg.fixrows[-1].captions[0].caption:= 'Name';
 sg.fixrows[-1].captions[1].caption:= 'City';
 sg.fixrows[-1].captions[2].caption:= 'Age';
 sg.items[mgc(0,0)]:= 'Anna';
 sg.items[mgc(1,0)]:= 'Madrid';
 sg.items[mgc(2,0)]:= '34';
 sg.items[mgc(0,1)]:= 'Bob';
 sg.items[mgc(1,1)]:= 'Paris';
 sg.items[mgc(2,1)]:= '41';
 sg.items[mgc(0,2)]:= 'Carla';
 sg.items[mgc(1,2)]:= 'Rome';
 sg.items[mgc(2,2)]:= '29';
 sl:= tslider.create(fo);
 sl.parentwidget:= fo;
 sl.value:= 0.5;
 sl.bounds_x:= 10;
 sl.bounds_y:= 365;
 sl.bounds_cx:= 200;
 sl.bounds_cy:= 24;
 pb:= tprogressbar.create(fo);
 pb.parentwidget:= fo;
 pb.value:= 0.3;
 pb.bounds_x:= 10;
 pb.bounds_y:= 400;
 pb.bounds_cx:= 200;
 pb.bounds_cy:= 24;
 advbut:= tbutton.create(fo);
 advbut.parentwidget:= fo;
 advbut.caption:= 'Advance progress';
 advbut.bounds_x:= 220;
 advbut.bounds_y:= 400;
 advbut.bounds_cx:= 150;
 advbut.bounds_cy:= 28;
 advbut.onexecute:= @tester.doadvance;
 msgbut:= tbutton.create(fo);
 msgbut.parentwidget:= fo;
 msgbut.caption:= 'Message box';
 msgbut.bounds_x:= 10;
 msgbut.bounds_y:= 440;
 msgbut.bounds_cx:= 110;
 msgbut.bounds_cy:= 28;
 msgbut.onexecute:= @tester.domessage;
 askbut:= tbutton.create(fo);
 askbut.parentwidget:= fo;
 askbut.caption:= 'Yes/No';
 askbut.bounds_x:= 130;
 askbut.bounds_y:= 440;
 askbut.bounds_cx:= 110;
 askbut.bounds_cy:= 28;
 askbut.onexecute:= @tester.doask;
 formbut:= tbutton.create(fo);
 formbut.parentwidget:= fo;
 formbut.caption:= 'Modal form';
 formbut.bounds_x:= 250;
 formbut.bounds_y:= 440;
 formbut.bounds_cx:= 110;
 formbut.bounds_cy:= 28;
 formbut.onexecute:= @tester.doform;
 say('1c2 creating menu');
 mm:= tmainmenu.create(fo);
 mm.menu.submenu.insert(0,['&File','&Edit'],[],[],[]);
 mm.menu.submenu[0].submenu.insert(0,['&Open','&Save','E&xit'],[],[],[]);
 mm.menu.submenu[0].submenu[0].onexecute:= @tester.doexec;
 mm.menu.submenu[0].submenu[1].onexecute:= @tester.doexec;
 mm.menu.submenu[0].submenu[2].onexecute:= @tester.doexit;
 mm.menu.submenu[1].submenu.insert(0,['&Wrap lines','&Big font','&Small font',
                                                  '&Disabled item'],[],[],[]);
 mm.menu.submenu[1].submenu[0].options:= [mao_checkbox];
 mm.menu.submenu[1].submenu[1].options:= [mao_radiobutton];
 mm.menu.submenu[1].submenu[2].options:= [mao_radiobutton];
 mm.menu.submenu[1].submenu[3].state:= [as_disabled];
 fo.mainmenu:= mm;
 say('1d showing');
 fo.show();
 tester.start();
 say('2 running');
 application.run();
 say('3 finished');
 {$ifdef unix}
 atspidisable();
 say('4 atspi stopped');
 {$endif}
 {$ifdef mswindows}
 msaadisable();
 say('4 msaa stopped');
 {$endif}
end.
