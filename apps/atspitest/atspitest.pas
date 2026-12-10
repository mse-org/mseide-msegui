{ AT-SPI step 1: connect to the accessibility bus and announce this
  application to the registry (org.a11y.atspi.Socket.Embed).
  Nothing is served yet, Orca will show the application without content.
  The connection is made from a timer, after the application is running. }
program atspitest;
{$ifdef FPC}{$mode objfpc}{$h+}{$endif}
uses
 {$ifdef FPC}{$ifdef unix}cthreads,{$endif}{$endif}
 classes,msegui,mseforms,msetypes,msestrings,msetimer,msedbus,
 msedbusinterface,sysutils;

const
 rootpath = '/org/a11y/atspi/accessible/root';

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
   fsess,fa11y: tdbusservice;
   ftimer: tsimpletimer;
   procedure dotimer(const sender: tobject);
  public
   constructor create();
 end;

constructor ttester.create();
begin
 ftimer:= tsimpletimer.create(300000,@dotimer,true,[to_single]);
end;

procedure ttester.dotimer(const sender: tobject);
var
 addr,uname,rpath: string;
 ar: variantvaluearty;
 rec: variantvaluety;
 ok: boolean;
begin
 addr:= '';
 say('libdbus loaded: '+booltostr(initializedbus([]),true));
 fsess:= tdbusservice.create();
 try
  ok:= fsess.connect();
 except
  on e: exception do begin
   say('exception in connect: '+e.classname+': '+e.message);
   ok:= false;
  end;
 end;
 if not ok then begin
  say('session bus failed, dbuslasterror: "'+dbuslasterror+'"');
  exit;
 end;
 say('session bus ok: '+fsess.dbusid);
 if not fsess.dbuscallmethod('org.a11y.Bus','/org/a11y/bus','org.a11y.Bus',
                        'GetAddress',[],[dbt_string],[@addr]) then begin
  say('GetAddress failed: '+dbuslasterror);
  exit;
 end;
 say('a11y bus address: '+addr);
 fa11y:= tdbusservice.create();
 if not fa11y.connectaddress(addr) then begin
  say('connect to the a11y bus failed: '+dbuslasterror);
  exit;
 end;
 uname:= fa11y.dbusid;
 rpath:= rootpath;
 say('connected to the a11y bus as '+uname);
 ar:= nil;
 setlength(ar,2);
 ar[0]:= variantvalue(uname);                //(so) = (name,path)
 ar[1]:= variantvalue(rpath,[vf_objpath]);
 fillchar(rec,sizeof(rec),0);
 rec.kind:= vvk_record;
 rec.vvariantar.data:= pointer(ar);
 rec.vvariantar.typinfo:= nil;
 //the reply is a struct which dbuscallmethod can not read yet, so false
 //with a message about the returned params is expected
 if fa11y.dbuscallmethod('org.a11y.atspi.Registry',rootpath,
            'org.a11y.atspi.Socket','Embed',[rec],[],[]) then begin
  say('Embed ok');
 end
 else begin
  say('Embed done, dbuslasterror: '+dbuslasterror);
 end;
end;

var
 fo: tmainform;
 tester: ttester;
begin
 say('1 start');
 application.createform(tmainform,fo);
 say('2 form created');
 fo.caption:= 'atspitest';
 fo.show();
 tester:= ttester.create();
 say('3 timer created, running');
 application.run();
 say('4 finished');
end.
