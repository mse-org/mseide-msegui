{ AT-SPI step 3 (batches A and B1): test program for mseatspi.pas.
  Shows a window with a main menu, a label, a button, an edit field and two
  check boxes and publishes them on the accessibility bus. Start Orca (orca &) and then
  ./atspitest > /tmp/atspitest.log 2>&1 &
  Things to try: type and delete characters in the edit field (Orca echoes
  them), toggle a check box with the space key ("checked" / "not checked"),
  press the button with Orca's "click" command (log: "button executed").
  Menus: press F10 (or Alt+F), walk through the menu bar and the menus with
  the arrow keys. Orca should speak the items, for example "Open, menu item",
  "Wrap lines, check menu item, not checked", "Disabled item, dimmed". }
program atspitest;
{$ifdef FPC}{$mode objfpc}{$h+}{$endif}
uses
 {$ifdef FPC}{$ifdef unix}cthreads,{$endif}{$endif}
 classes,msegui,mseforms,msetypes,msestrings,msetimer,msesimplewidgets,
msegrids,mseeditglob,
 msedataedits,msegraphedits,msemenus,msetabs,mseact,mseatspi,sysutils;

var
 sdldebug: boolean = true;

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
   procedure start();
 end;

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

procedure ttester.dotimer(const sender: tobject);
begin
 if atspienable() then begin
  say('AT-SPI enabled');
 end
 else begin
  say('AT-SPI failed: '+atspilasterror());
 end;
end;

var
 fo: tmainform;
 lab: tlabel;
 but: tbutton;
 ed: tstringedit;
 cb1,cb2: tbooleanedit;
 mm: tmainmenu;
 tb: ttabbar;
 sg: tstringgrid;
 tester: ttester;
begin
 atspidebug:= sdldebug;
 say('1 start');
 tester:= ttester.create();         //the timer is started after the show
 application.createform(tmainform,fo);
 say('1a form created');
 fo.caption:= 'atspitest';
 fo.bounds_cx:= 400;
 fo.bounds_cy:= 380;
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
 tb.optionswidget:= defaultoptionswidget;     //allow focus (default is no focus)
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
 sg.rowcount:= 4;
 sg.items[mgc(0,0)]:= 'Anna';
 sg.items[mgc(1,0)]:= 'Madrid';
 sg.items[mgc(2,0)]:= '34';
 sg.items[mgc(0,1)]:= 'Bob';
 sg.items[mgc(1,1)]:= 'Paris';
 sg.items[mgc(2,1)]:= '41';
 sg.items[mgc(0,2)]:= 'Carla';
 sg.items[mgc(1,2)]:= 'Rome';
 sg.items[mgc(2,2)]:= '29';
 sg.fixrows.count:= 1;
 sg.fixrows[-1].captions.count:= 3;
 sg.fixrows[-1].captions[0].caption:= 'Name';
 sg.fixrows[-1].captions[1].caption:= 'City';
 sg.fixrows[-1].captions[2].caption:= 'Age';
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
 atspidisable();
 say('4 atspi stopped');
end.
