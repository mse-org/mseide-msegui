{ AT-SPI step 3 (batch A): test program for mseatspi.pas.
  Shows a window with a label, a button, an edit field and two check boxes
  and publishes them on the accessibility bus. Start Orca (orca &) and then
  ./atspitest > /tmp/atspitest.log 2>&1 &
  Things to try: type and delete characters in the edit field (Orca echoes
  them), toggle a check box with the space key ("checked" / "not checked"),
  press the button with Orca's "click" command (log: "button executed"). }
program atspitest;
{$ifdef FPC}{$mode objfpc}{$h+}{$endif}
uses
 {$ifdef FPC}{$ifdef unix}cthreads,{$endif}{$endif}
 classes,msegui,mseforms,msetypes,msestrings,msetimer,msesimplewidgets,
 msedataedits,msegraphedits,mseatspi,sysutils;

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
 tester: ttester;
begin
 atspidebug:= sdldebug;
 say('1 start');
 tester:= ttester.create();         //the timer is started after the show
 application.createform(tmainform,fo);
 say('1a form created');
 fo.caption:= 'atspitest';
 fo.bounds_cx:= 400;
 fo.bounds_cy:= 260;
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
 say('1d showing');
 fo.show();
 tester.start();
 say('2 running');
 application.run();
 say('3 finished');
end.
