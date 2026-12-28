{ MSEgui Copyright (c) 1999-2011 by Martin Schreiber

    See the file COPYING.MSE, included in this distribution,
    for details about the copyright.

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.
}

unit msesdlgdi;
{$ifdef FPC}{$mode objfpc}{$h+}{$endif}

{.$define sdl8x8font}

interface
uses
 msegraphics,msetypes,msestrings,mseguiglob,{$ifdef usesdl3}sdl3msegui{$else}{$ifdef usesdl2}sdl2msegui{$endif}{$endif},msebitmap,mseftfontcache,
 msefontcache, msesysutils{$ifdef usesdl2},sdl2_gfxprimitives{$endif};

const
 radtodeg = 360/(2*pi);


procedure init;
procedure deinit;

function sdlgetgdifuncs: pgdifunctionaty;
//function sdlgetgdinum: integer;
procedure sdlinitdefaultfont;
function sdlgetdefaultfontnames: defaultfontnamesty;


implementation
uses
 mseguiintf,msegraphutils,msesysintf1,sysutils,msegenericgdi{$ifdef usesdl3},sdl3api{$endif};

var
fgrgb,bgrgb: rgbtriplety;
 fgraw: longword;
  currentrop: rasteropty;
  ropgc: ptruint;           // gc handle currentrop was set for

type
 shapety = (fs_copyarea,fs_rect,fs_ellipse,fs_arc,fs_polygon);

 gcflagty = (gcf_backgroundbrushvalid,
             gcf_colorbrushvalid,gcf_patternbrushvalid,gcf_rasterop,
             gcf_selectforegroundbrush,gcf_selectbackgroundbrush,
             gcf_foregroundpenvalid,
             gcf_selectforegroundpen,gcf_selectnullpen,gcf_selectnullbrush,
             gcf_ispatternpen,gcf_isopaquedashpen,
                          gcf_last = 31);
            //-> longword
 gcflagsty = set of gcflagty;

 tsimplebitmap1 = class(tsimplebitmap);
 tcanvas1 = class(tcanvas);
 tfont1 = class(tfont);

const
 defaultfontname = 'Tahoma';
// defaultfontname = 'MS Sans Serif';
 defaultfontnames: defaultfontnamesty =
  //stf_default           stf_empty stf_unicode stf_menu stf_message stf_hint stf_report
   (defaultfontname,          '',       '',         '',      '',     '', 'Arial',
  //stf_proportional stf_fixed,
   defaultfontname,         'Courier New',
  //stf_helvetica stf_roman          stf_courier
    'Arial',     'Times New Roman', 'Courier New');

type
 tsdlftfontcache = class(tftfontcache)
  protected
   procedure drawglyph(var drawinfo: drawinfoty; const pos: pointty;
                                      const bitmap: pbitmapdataty); override;
  public
   function drawscale(const drawinfo: drawinfoty): integer; override;
   procedure drawstring16(var drawinfo: drawinfoty;
                                    const afont: fontty); override;
 end;

var
 ffontcache: tsdlftfontcache;

type
 backbufty = record
  renderer: ptruint;
  window: winidty;
  surf: PSDL_Surface;
  pres: ptruint;       // Wayland: renderer used to present the back surface
  scale: integer;      // HiDPI: back surface pixels per logical pixel
 end;

var
 backbufs: array of backbufty;

function findbackbuf(arenderer: ptruint): integer;
var
 i: integer;
begin
 result:= -1;
 for i:= 0 to high(backbufs) do begin
  if backbufs[i].renderer = arenderer then begin
   result:= i;
   break;
  end;
 end;
end;

function gcscale(arenderer: ptruint): integer;
          //pixels per logical pixel of the surface behind the renderer,
          //1 for pixmaps and the measuring gc
var
 i: integer;
begin
 result:= 1;
 i:= findbackbuf(arenderer);
 if (i >= 0) and (backbufs[i].scale > 1) then begin
  result:= backbufs[i].scale;
 end;
end;

function fontcache: tsdlftfontcache;
begin
 if ffontcache = nil then begin
  tsdlftfontcache.create(tftfontcache(ffontcache));
 end;
 result:= ffontcache;
end;

procedure tsdlftfontcache.drawglyph(var drawinfo: drawinfoty;
                     const pos: pointty; const bitmap: pbitmapdataty);
var
 surf: PSDL_Surface;
 sp: CSDL_Surface;
 tex: SDL_Texture;
 rect1: SDL_Rect;
 x,y: integer;
 src: pbyte;
 dst: PLongword;
 fgpix: longword;
begin
 with bitmap^ do begin
  if (width <= 0) or (height <= 0) then begin
   exit;
  end;
  surf:= SDL_CreateRGBSurface(0,width,height,32,
                  $00FF0000,$0000FF00,$000000FF,$FF000000);
  if surf = 0 then begin
   exit;
  end;
  sp:= CSDL_Surface(ptruint(surf));
  fgpix:= (longword(fgrgb.red) shl 16) or (longword(fgrgb.green) shl 8) or
                                                          fgrgb.blue;
  src:= pbyte(@data);
  for y:= 0 to height-1 do begin
   // rows are stored bottom-up: write them from the last row up
   dst:= PLongword(ptruint(sp^.pixels) + ptruint((height-1-y)*sp^.pitch));
   for x:= 0 to width-1 do begin
    dst^:= (longword(src^) shl 24) or fgpix;
    inc(src);
    inc(dst);
   end;
  end;
  tex:= SDL_CreateTextureFromSurface(drawinfo.gc.handle,surf);
  if tex <> 0 then begin
   SDL_SetTextureBlendMode(tex,SDL_BLENDMODE_BLEND);
   rect1.x:= pos.x;               // already includes origin and left bearing
   rect1.y:= pos.y - height;      // pos.y is the bottom edge of the glyph
   rect1.w:= width;
   rect1.h:= height;

   SDL_RenderCopy(drawinfo.gc.handle,tex,nil,@rect1);
   SDL_DestroyTexture(tex);
  end;
  SDL_FreeSurface(surf);
 end;
end;

function tsdlftfontcache.drawscale(const drawinfo: drawinfoty): integer;
begin
 result:= gcscale(drawinfo.gc.handle);
end;

procedure tsdlftfontcache.drawstring16(var drawinfo: drawinfoty;
                                                  const afont: fontty);
var
 rect1: rectty;
 rect2: SDL_Rect;
 sc: integer;
begin
 if df_opaque in drawinfo.gc.drawingflags then begin
  if textbackgroundrect(drawinfo,afont,rect1) then begin
   sc:= gcscale(drawinfo.gc.handle);
   rect2.x:= (rect1.x + drawinfo.origin.x) * sc;
   rect2.y:= (rect1.y + drawinfo.origin.y) * sc;
   rect2.w:= rect1.cx * sc;
   rect2.h:= rect1.cy * sc;
   SDL_SetRenderDrawBlendMode(drawinfo.gc.handle,SDL_BLENDMODE_NONE);
   SDL_SetRenderDrawColor(drawinfo.gc.handle,bgrgb.red,bgrgb.green,
                                      bgrgb.blue,255 - bgrgb.res);
   SDL_RenderFillRect(drawinfo.gc.handle,@rect2);
  end;
 end;
 inherited;
end;

function sdlgetdefaultfontnames: defaultfontnamesty;
begin
 result:= defaultfontnames;
end;

procedure gdi_setcliporigin(var drawinfo: drawinfoty);
begin
// debugwriteln('gde_notimplemented');
end;

procedure gdi_createpixmap(var drawinfo: drawinfoty); //gdifunc
begin
 with drawinfo.createpixmap do begin
  pixmap:= gui_createpixmap(size,0,false,copyfrom);
 end;
end;

procedure gdi_pixmaptoimage(var drawinfo: drawinfoty); //gdifunc
begin
 with drawinfo.pixmapimage do begin
  gui_pixmaptoimage(pixmap,image,drawinfo.gc.handle);
 end;
end;

procedure gdi_imagetopixmap(var drawinfo: drawinfoty); //gdifunc
begin
 with drawinfo.pixmapimage do begin
  error:= gui_imagetopixmap(image,pixmap,drawinfo.gc.handle);
 end;
end;

var
 dummysurface: PSDL_Surface;     // unit level, created on first use
var
 windowrenderer: ptruint;



//
procedure gdi_creategc(var drawinfo: drawinfoty);
var
 int3,bw,bh,ww,wh,dens: integer;
 arenderer: ptruint;
 bsurf: PSDL_Surface;
 disp: SDL_Rect;
 str1: string;
{$if defined(usesdl3) or defined(usesdl2)}
 pxw,pxh: integer;
 dd: single;
{$endif}
begin
 with drawinfo.creategc do begin
  if sdldebug then begin
   writeln('CREATEGC kind=',ord(kind),' paintdevice=',ptruint(paintdevice));
   flush(output);
  end;
  gcpo^.gdifuncs:= gui_getgdifuncs;
  error:= gde_creategc;
  case kind of
   gck_pixmap: begin
    gcpo^.handle:= SDL_CreateSoftwareRenderer(paintdevice);
    error:= SDL_CheckErrorGDI('creategc');
   end;
   gck_screen: begin
    if paintdevice = 0 then begin
     // no window: measuring canvas used by fonts, never draws
     if dummysurface = 0 then begin
      dummysurface:= SDL_CreateRGBSurface(0,1,1,32,
                       $00FF0000,$0000FF00,$000000FF,$FF000000);
     end;
     arenderer:= SDL_CreateSoftwareRenderer(dummysurface);
    end
    else begin
     // window: draw into a back surface of our own
     ww:= 0;
     wh:= 0;
     SDL_GetWindowSize(paintdevice,ww,wh);
     dens:= 1;
{$ifdef usesdl3}
     // HiDPI: the window was created with the high pixel density flag, the
     // back surface gets "dens" pixels per logical pixel. A fractional
     // density is rounded up, gdi_endpaint scales the result down.
     pxw:= ww;
     pxh:= wh;
     dd:= x3_getwindowpixeldensity(pointer(ptruint(paintdevice)));
     x3_getwindowsizeinpixels(pointer(ptruint(paintdevice)),pxw,pxh);
     if dd > 1.05 then begin
      dens:= trunc(dd);
      if dd - dens > 0.05 then begin
       inc(dens);
      end;
     end;
{$endif}
{$ifdef usesdl2}
     // HiDPI (native Wayland only, other SDL2 drivers report pixels = size)
     pxw:= ww;
     pxh:= wh;
     SDL_GetWindowSizeInPixels(paintdevice,pxw,pxh);
     dd:= 1;
     if ww > 0 then begin
      dd:= pxw / ww;
     end;
     if dd > 1.05 then begin
      dens:= trunc(dd);
      if dd - dens > 0.05 then begin
       inc(dens);
      end;
     end;
{$endif}
     str1:= getenvironmentvariable('MSESDLSCALE'); // 1 = off, 2..4 = force
     if str1 <> '' then begin
      dens:= strtointdef(str1,dens);
     end;
     if dens < 1 then begin
      dens:= 1;
     end;
     if dens > 4 then begin
      dens:= 4;
     end;
{$if defined(usesdl3) or defined(usesdl2)}
     if sdldebug then begin
      writeln('CREATEGC density=',dd:0:3,' window=',ww,'x',wh,
                         ' pixels=',pxw,'x',pxh,' backscale=',dens);
      flush(output);
     end;
{$endif}
     fillchar(disp,sizeof(disp),0);
     SDL_GetDisplayBounds(0,@disp);
     if disp.w <= 0 then begin
      disp.w:= 1024;
     end;
     if disp.h <= 0 then begin
      disp.h:= 768;
     end;
     bw:= disp.w;
     if ww > bw then begin
      bw:= ww;
     end;
     bh:= disp.h;
     if wh > bh then begin
      bh:= wh;
     end;
     bsurf:= SDL_CreateRGBSurface(0,bw*dens,bh*dens,32,
                       $00FF0000,$0000FF00,$000000FF,$FF000000);
     arenderer:= 0;
     if bsurf <> 0 then begin
      SDL_SetSurfaceBlendMode(bsurf,SDL_BLENDMODE_NONE);
      arenderer:= SDL_CreateSoftwareRenderer(bsurf);
      if arenderer <> 0 then begin
       setlength(backbufs,length(backbufs)+1);
       with backbufs[high(backbufs)] do begin
        renderer:= arenderer;
        window:= paintdevice;
        surf:= bsurf;
        pres:= 0;
        scale:= dens;
       end;
      end
      else begin
       SDL_FreeSurface(bsurf);
      end;
     end;
     if arenderer = 0 then begin
      // fallback: renderer on the window itself
      int3:= -1;
      arenderer:= SDL_CreateRenderer(paintdevice,int3,SDL_RENDERER_SOFTWARE);
      if sdldebug then begin
       writeln('CREATEGC fallback renderer=',arenderer);
       flush(output);
      end;
     end;
    end;
    gcpo^.handle:= arenderer;
    if arenderer <> 0 then begin
     windowrenderer:= arenderer;
     error:= gde_ok;
    end;
    if sdldebug then begin
     writeln('CREATEGC screen handle=',arenderer,' error=',ord(error));
     flush(output);
    end;
   end;
   else begin
    // printer/metafile: not supported, same dummy so nothing crashes
    if dummysurface = 0 then begin
     dummysurface:= SDL_CreateRGBSurface(0,1,1,32,
                      $00FF0000,$0000FF00,$000000FF,$FF000000);
    end;
    gcpo^.handle:= SDL_CreateSoftwareRenderer(dummysurface);
    if gcpo^.handle <> 0 then begin
     error:= gde_ok;
    end;
   end;
  end;
 end;
end;
//

procedure gdi_destroygc(var drawinfo: drawinfoty);
var
 i: integer;
begin
 if drawinfo.gc.handle = windowrenderer then begin
  windowrenderer:= 0;
 end;
 if drawinfo.gc.handle <> 0 then begin
  i:= findbackbuf(drawinfo.gc.handle);
  if (i >= 0) and (backbufs[i].pres <> 0) then begin
   SDL_DestroyRenderer(backbufs[i].pres);   // before the window goes away
   backbufs[i].pres:= 0;
  end;
  SDL_DestroyRenderer(drawinfo.gc.handle);
  i:= findbackbuf(drawinfo.gc.handle);
  if i >= 0 then begin
   SDL_FreeSurface(backbufs[i].surf);
   backbufs[i]:= backbufs[high(backbufs)];
   setlength(backbufs,high(backbufs));
  end;
  SDL_CheckError('destroygc');
 end;
end;

procedure gdi_changegc(var drawinfo: drawinfoty);
var
 ar1: rectarty;
 int1,sc: integer;
 rect1: SDL_Rect;
 x1,y1,x2,y2: integer;
 rgbcolor: rgbtriplety;
begin
 with drawinfo.gcvalues^,drawinfo.gc do begin
  if gvm_colorforeground in mask then begin
   rgbcolor:= colortorgb(colorforeground);
   fgrgb.red:= rgbcolor.blue;
   fgrgb.green:= rgbcolor.green;
   fgrgb.blue:= rgbcolor.red;
   fgrgb.res:= rgbcolor.res;
   fgraw:= longword(colorforeground);

  end;
  if gvm_colorbackground in mask then begin
   rgbcolor:= colortorgb(colorbackground);
   bgrgb.red:= rgbcolor.blue;
   bgrgb.green:= rgbcolor.green;
   bgrgb.blue:= rgbcolor.red;
   bgrgb.res:= rgbcolor.res;
  end;
  if mask * [gvm_linewidth,gvm_dashes,gvm_capstyle,gvm_joinstyle] <> [] then begin
  end;
 if gvm_rasterop in mask then begin
   currentrop:= rasterop;
   ropgc:= handle;
   if sdldebug then begin
    writeln('ROP ',ord(rasterop));
   end;
  end;
  if gvm_brush in mask then begin
  end;
  if gvm_brushorigin in mask then begin
  end;
  if gvm_clipregion in mask then begin
   sc:= gcscale(handle);
   if clipregion <> 0 then begin
    ar1:= gui_regiontorects(clipregion);
    if ar1 <> nil then begin
     // bounding box of all rects (SDL2 has only one clip rect)
     x1:= ar1[0].pos.x;
     y1:= ar1[0].pos.y;
     x2:= x1 + ar1[0].size.cx;
     y2:= y1 + ar1[0].size.cy;
     for int1:= 1 to high(ar1) do begin
      if ar1[int1].pos.x < x1 then x1:= ar1[int1].pos.x;
      if ar1[int1].pos.y < y1 then y1:= ar1[int1].pos.y;
      if ar1[int1].pos.x + ar1[int1].size.cx > x2 then
                                 x2:= ar1[int1].pos.x + ar1[int1].size.cx;
      if ar1[int1].pos.y + ar1[int1].size.cy > y2 then
                                 y2:= ar1[int1].pos.y + ar1[int1].size.cy;
     end;
     rect1.x:= (x1 + cliporigin.x) * sc;     // device pixels
     rect1.y:= (y1 + cliporigin.y) * sc;
     rect1.w:= (x2 - x1) * sc;
     rect1.h:= (y2 - y1) * sc;
     SDL_RenderSetClipRect(handle,@rect1);
    end
    else begin
     rect1.x:= 0; rect1.y:= 0; rect1.w:= 0; rect1.h:= 0;   // empty region
     SDL_RenderSetClipRect(handle,@rect1);
    end;
   end
   else begin
    SDL_RenderSetClipRect(handle,nil);                     // no clipping
   end;
   SDL_CheckError('SDL_RenderSetClipRect');
  end;
  if gvm_font in mask then begin
   //the font belongs to the gc, a global variable would be overwritten by
   //other gcs (measuring gc, other windows) and text drawn in a wrong style
   platformdata[0]:= pointer(ptruint(font));
  end;
 end;
end;

procedure gdi_getcanvasclass(var drawinfo: drawinfoty); //gdifunc
begin
 //dummy
end;

function firstredrow(sp: CSDL_Surface): integer;
var
 y: integer;
 p: PLongword;
begin
 result:= -1;
 for y:= 0 to sp^.h-1 do begin
  p:= PLongword(ptruint(sp^.pixels) + ptruint(y*sp^.pitch) + 40); // x = 10
  if (p^ and $00FFFFFF) = $00FF0000 then begin
   result:= y;
   exit;
  end;
 end;
end;
var
 lastpaintw,lastpainth: integer;
 endpaintreported: boolean;

var
 endpaintcount: integer;

procedure gdi_endpaint(var drawinfo: drawinfoty); //gdifunc
var
 i,ww,wh,sc,dw,dh,pxw,pxh: integer;
{$ifdef usesdl3}
 res: integer;
{$endif}
 wsurf: PSDL_Surface;
 sp,wp: CSDL_Surface;
 r: SDL_Rect;
 idx: integer;
 tsurf: PSDL_Surface;
 pr: SDL_Renderer;
 tex: SDL_Texture;
 dr: SDL_Rect;
 userenderer,done,scaledpresent: boolean;
 outw,outh: integer;
begin
 userenderer:= false;
{$ifdef usesdl2}
 userenderer:= string(SDL_GetCurrentVideoDriver) = 'wayland';
{$endif}
 i:= findbackbuf(drawinfo.gc.handle);
 if sdldebug and (endpaintcount < 80) then begin
  writeln('ENDPAINT call gc=',ptruint(drawinfo.gc.handle),' backbuf index=',i);
  flush(output);
 end;
 if i >= 0 then begin
  with backbufs[i] do begin
   ww:= 0;
   wh:= 0;
   SDL_GetWindowSize(window,ww,wh);          // logical size
   sc:= scale;
   dw:= ww * sc;                             // size in back surface pixels
   dh:= wh * sc;
   pxw:= dw;                                 // size of the window in pixels
   pxh:= dh;
   scaledpresent:= false;
{$ifdef usesdl2}
   SDL_GetWindowSizeInPixels(window,pxw,pxh);
   scaledpresent:= (pxw <> dw) or (pxh <> dh);
{$endif}
{$ifdef usesdl3}
   x3_getwindowsizeinpixels(pointer(ptruint(window)),pxw,pxh);
   scaledpresent:= (pxw <> dw) or (pxh <> dh);
   //SDL3: only Wayland popups use the renderer, the software window
   //surface of a popup is not shown by the compositor until the pointer
   //enters it
   userenderer:= (string(SDL_GetCurrentVideoDriver) = 'wayland') and
        ((SDL_GetWindowFlags(window) and $00080000) <> 0);
{$endif}
   sp:= CSDL_Surface(ptruint(surf));

   if sdldebug and (endpaintcount < 80) then begin
    writeln('ENDPAINT gc=',ptruint(drawinfo.gc.handle),' backbuf=',i,
            ' win=',ptruint(window),' surf=',ptruint(surf),
            ' logical=',ww,'x',wh,' scale=',sc,' pixels=',pxw,'x',pxh);
    flush(output);
   end;

   if dw > sp^.w then begin
    dw:= sp^.w;
   end;
   if dh > sp^.h then begin
    dh:= sp^.h;
   end;
   r.x:= 0;
   r.y:= 0;
   r.w:= dw;
   r.h:= dh;
   done:= false;
   if userenderer and (dw > 0) and (dh > 0) then begin
    // show the back surface through a renderer on the window
    pr:= pres;
    if pr = 0 then begin
     idx:= -1;
     pr:= SDL_CreateRenderer(window,idx,0);
     pres:= pr;
    end;
    if pr <> 0 then begin
     tsurf:= SDL_CreateRGBSurface(0,dw,dh,32,
                    $00FF0000,$0000FF00,$000000FF,$FF000000);
     if tsurf <> 0 then begin
      SDL_SetSurfaceBlendMode(tsurf,SDL_BLENDMODE_NONE);
      SDL_UpperBlit(surf,@r,tsurf,nil);
      tex:= SDL_CreateTextureFromSurface(pr,tsurf);
      if tex <> 0 then begin
       SDL_SetRenderDrawColor(pr,208,208,208,255);
       SDL_RenderClear(pr);
       dr.x:= 0;
       dr.y:= 0;
       dr.w:= pxw;                  // the renderer works in window pixels
       dr.h:= pxh;
{$ifdef usesdl2}
       outw:= 0;
       outh:= 0;
       SDL_GetRendererOutputSize(pr,@outw,@outh);
       if (outw > 0) and (outh > 0) then begin
        dr.w:= outw;
        dr.h:= outh;
       end;
{$endif}
       SDL_RenderCopy(pr,tex,nil,@dr);
       SDL_DestroyTexture(tex);
      end;
      SDL_FreeSurface(tsurf);
     end;
     SDL_RenderPresent(pr);
     done:= true;
     if sdldebug and (endpaintcount < 80) then begin
      inc(endpaintcount);
      writeln('ENDPAINT renderer window=',ww,'x',wh,
       ' px10,10=',inttohex(pdword(pbyte(sp^.pixels)+10*sp^.pitch+40)^,8),
       ' px50,50=',inttohex(pdword(pbyte(sp^.pixels)+50*sp^.pitch+200)^,8));
      flush(output);
     end;
    end
    else begin
     if sdldebug then begin
      writeln('ENDPAINT popup renderer failed: ',string(SDL_GetError));
      flush(output);
     end;
    end;
   end;
   if not done then begin
    wsurf:= SDL_GetWindowSurface(window);
{$ifdef usesdl3}
    if wsurf <> 0 then begin
     wp:= CSDL_Surface(ptruint(wsurf));
     if (wp^.w <> pxw) or (wp^.h <> pxh) then begin
      // SDL3 keeps the old window surface after a programmatic resize,
      // the window surface has the size in pixels
      SDL_DestroyWindowSurface(window);
      wsurf:= SDL_GetWindowSurface(window);
     end;
    end;
{$endif}
    if wsurf <> 0 then begin
     wp:= CSDL_Surface(ptruint(wsurf));
     if sdldebug and (endpaintcount < 80) then begin
      inc(endpaintcount);
      writeln('ENDPAINT window=',ww,'x',wh,' winsurface=',wp^.w,'x',wp^.h,
              ' pitch=',wp^.pitch,' back=',sp^.w,'x',sp^.h);
      flush(output);
     end;
     // plain copy, no alpha blending over the (zeroed) window surface
     SDL_SetSurfaceBlendMode(surf,SDL_BLENDMODE_NONE);
{$ifdef usesdl2}
     if scaledpresent then begin
      // stretch to the window pixel size (fractional density)
      dr.x:= 0;
      dr.y:= 0;
      dr.w:= wp^.w;
      dr.h:= wp^.h;
      SDL_UpperBlitScaled(surf,@r,wsurf,@dr);
     end
     else begin
{$endif}
{$ifdef usesdl3}
     if scaledpresent then begin
      // back surface and window have different pixel sizes (fractional
      // density or a window without the high density flag): stretch
      dr.x:= 0;
      dr.y:= 0;
      dr.w:= wp^.w;
      dr.h:= wp^.h;
      x3_blitscaled(pointer(ptruint(surf)),px3rect(@r),
                       pointer(ptruint(wsurf)),px3rect(@dr),true);
     end
     else begin
{$endif}
      if r.w > wp^.w then begin
       r.w:= wp^.w;
      end;
      if r.h > wp^.h then begin
       r.h:= wp^.h;
      end;
      SDL_UpperBlit(surf,@r,wsurf,@r);
{$ifdef usesdl2}
     end;
{$endif}
{$ifdef usesdl3}
     end;
     res:= SDL_UpdateWindowSurface(window);
     if sdldebug and (endpaintcount < 80) then begin
      writeln('ENDPAINT update res=',res,' err=',string(SDL_GetError));
      flush(output);
     end;
{$else}
     SDL_UpdateWindowSurface(window);
{$endif}
    end
    else begin
     if sdldebug and (endpaintcount < 80) then begin
      inc(endpaintcount);
      writeln('ENDPAINT no window surface: ',string(SDL_GetError));
      flush(output);
     end;
    end;
   end;
  end;
 end
 else begin
  if sdldebug and (endpaintcount < 80) then begin
   writeln('ENDPAINT no backbuf, SDL_RenderPresent only');
   flush(output);
  end;
  SDL_RenderPresent(drawinfo.gc.handle);
 end;
 SDL_CheckError('endpaint');
end;

procedure gdi_movewindowrect(var drawinfo: drawinfoty); //gdifunc
begin
 with drawinfo.moverect do begin
  gui_movewindowrect(drawinfo.paintdevice,dist^,rect^);
 end;
end;

procedure drawlinedev(renderer: SDL_Renderer; x1,y1,x2,y2,awidth: integer;
                                                      acolor: rgbtriplety);
          //device pixel coordinates, origin already added
var
 i,half,dx,dy: integer;
begin
 SDL_SetRenderDrawColor(renderer,acolor.red,acolor.green,acolor.blue,
                                                         255-acolor.res);
 if awidth <= 1 then begin
  SDL_RenderDrawLine(renderer,x1,y1,x2,y2);
 end
 else begin
  dx:= abs(x2-x1);
  dy:= abs(y2-y1);
  half:= awidth div 2;
  for i:= -half to awidth-1-half do begin
   if dx >= dy then begin
    SDL_RenderDrawLine(renderer,x1,y1+i,x2,y2+i);
   end
   else begin
    SDL_RenderDrawLine(renderer,x1+i,y1,x2+i,y2);
   end;
  end;
 end;
 SDL_CheckError('drawlinedev');
end;

procedure drawsingleline(renderer: SDL_Renderer; const origin: pointty;
                 x1,y1,x2,y2,awidth: integer; acolor: rgbtriplety);
          //logical coordinates
var
 sc,h: integer;
begin
 sc:= gcscale(renderer);
 h:= sc div 2;                  //center of the logical pixel
 if awidth < 1 then begin
  awidth:= 1;
 end;
 drawlinedev(renderer,(x1+origin.x)*sc+h,(y1+origin.y)*sc+h,
                      (x2+origin.x)*sc+h,(y2+origin.y)*sc+h,awidth*sc,acolor);
end;

procedure gdi_flush(var drawinfo: drawinfoty); //gdifunc
begin
 // nothing to do, the back buffer is presented in gdi_endpaint
end;

procedure drawdotdev(renderer: SDL_Renderer; x,y,sc: integer);
var
 rect1: SDL_Rect;
begin
 if sc <= 1 then begin
  SDL_RenderDrawPoint(renderer,x,y);
 end
 else begin
  rect1.x:= x * sc;                    // one logical pixel
  rect1.y:= y * sc;
  rect1.w:= sc;
  rect1.h:= sc;
  SDL_RenderFillRect(renderer,@rect1);
 end;
end;

procedure drawdottedline(renderer: SDL_Renderer; const origin: pointty;
                 x1,y1,x2,y2: integer; acolor: rgbtriplety);
var
 i,n,dx,dy,sc: integer;
 xx,yy: real;
begin
 sc:= gcscale(renderer);
 inc(x1,origin.x); inc(y1,origin.y);
 inc(x2,origin.x); inc(y2,origin.y);
 SDL_SetRenderDrawColor(renderer,acolor.red,acolor.green,acolor.blue,
                                                         255-acolor.res);
 dx:= x2-x1;
 dy:= y2-y1;
 if abs(dx) > abs(dy) then begin
  n:= abs(dx);
 end
 else begin
  n:= abs(dy);
 end;
 if n = 0 then begin
  drawdotdev(renderer,x1,y1,sc);
 end
 else begin
  for i:= 0 to n do begin
   if (i and 1) = 0 then begin
    xx:= x1 + dx*i/n;
    yy:= y1 + dy*i/n;
    drawdotdev(renderer,round(xx),round(yy),sc);
   end;
  end;
 end;
 SDL_CheckError('drawdottedline');
end;

procedure gdi_drawlines(var drawinfo: drawinfoty);
var
 int1,lwidth: integer;
 rgb: rgbtriplety;
 pp: ppointaty;
 org: pointty;
 dotted: boolean;
begin

  if sdldebug then begin
  writeln('DRAWLINES brush=',df_brush in drawinfo.gc.drawingflags,
          ' rop=',ord(currentrop));
 end;

 with drawinfo do begin
  if points.count < 2 then exit;
  pp:= ppointaty(points.points);
  org:= origin;
  rgb:= colortorgb(acolorforeground);
  dotted:= df_brush in gc.drawingflags;
  lwidth:= (gcvalues^.lineinfo.width + linewidthroundvalue) shr linewidthshift;
  for int1:= 1 to points.count-1 do begin
   if dotted then begin
    drawdottedline(gc.handle,org,pp^[int1-1].x,pp^[int1-1].y,
                                 pp^[int1].x,pp^[int1].y,rgb);
   end
   else begin
    drawsingleline(gc.handle,org,pp^[int1-1].x,pp^[int1-1].y,
                                 pp^[int1].x,pp^[int1].y,lwidth,rgb);
   end;
  end;
  if points.closed then begin
   if dotted then begin
    drawdottedline(gc.handle,org,pp^[points.count-1].x,pp^[points.count-1].y,
                                 pp^[0].x,pp^[0].y,rgb);
   end
   else begin
    drawsingleline(gc.handle,org,pp^[points.count-1].x,pp^[points.count-1].y,
                                 pp^[0].x,pp^[0].y,lwidth,rgb);
   end;
  end;
 end;
end;

procedure gdi_drawlinesegments(var drawinfo: drawinfoty);
var
 int1,lwidth: integer;
 rgb: rgbtriplety;
 pp: ppointaty;
 org: pointty;
 dotted: boolean;
begin

  if sdldebug then begin
  writeln('DRAWSEGMENTS brush=',df_brush in drawinfo.gc.drawingflags,
          ' rop=',ord(currentrop));
 end;
 with drawinfo do begin
  pp:= ppointaty(points.points);
  org:= origin;
  rgb:= colortorgb(acolorforeground);
  dotted:= df_brush in gc.drawingflags;
  lwidth:= (gcvalues^.lineinfo.width + linewidthroundvalue) shr linewidthshift;
  for int1:= 0 to points.count div 2 - 1 do begin
   if dotted then begin
    drawdottedline(gc.handle,org,pp^[2*int1].x,pp^[2*int1].y,
                                 pp^[2*int1+1].x,pp^[2*int1+1].y,rgb);
   end
   else begin
    drawsingleline(gc.handle,org,pp^[2*int1].x,pp^[2*int1].y,
                                 pp^[2*int1+1].x,pp^[2*int1+1].y,lwidth,rgb);
   end;
  end;
 end;
end;

procedure gdi_drawellipse(var drawinfo: drawinfoty);
var
 i,n,rx,ry,rr,lwidth,sc,h: integer;
 cxd,cyd,rxd,ryd: integer;
 ang,step: real;
 rgb: rgbtriplety;
 xa,ya,xb,yb: integer;
begin
 with drawinfo,rect.rect^ do begin
  // MSEgui: x,y is the CENTER of the ellipse, cx,cy the full size
  rx:= cx div 2;
  ry:= cy div 2;
  if (rx <= 0) or (ry <= 0) then begin
   exit;
  end;
  sc:= gcscale(gc.handle);
  h:= sc div 2;
  cxd:= (origin.x + x) * sc + h;          // device pixels
  cyd:= (origin.y + y) * sc + h;
  rxd:= rx * sc;
  ryd:= ry * sc;
  if rxd > ryd then begin
   rr:= rxd;
  end
  else begin
   rr:= ryd;
  end;
  rgb:= colortorgb(acolorforeground);
  lwidth:= (gcvalues^.lineinfo.width + linewidthroundvalue) shr linewidthshift;
  if lwidth < 1 then begin
   lwidth:= 1;
  end;
  lwidth:= lwidth * sc;
  n:= round(pi*rr) + 8;
  if n > 720 then begin
   n:= 720;
  end;
  step:= 2*pi/n;
  xa:= cxd + rxd;
  ya:= cyd;
  for i:= 1 to n do begin
   ang:= i*step;
   xb:= cxd + round(cos(ang)*rxd);
   yb:= cyd - round(sin(ang)*ryd);
   drawlinedev(gc.handle,xa,ya,xb,yb,lwidth,rgb);
   xa:= xb;
   ya:= yb;
  end;
  SDL_CheckError('drawellipse');
 end;
end;

procedure gdi_fillelipse(var drawinfo: drawinfoty);
var
 yy,rx,ry,hw,sc,h: integer;
 cx0,cy0: integer;
 d: real;
 rect1: SDL_Rect;
begin
 with drawinfo, rect.rect^ do begin
  // MSEgui: x,y is the CENTER of the ellipse, cx,cy the full size
  rx:= cx div 2;
  ry:= cy div 2;
  if (rx <= 0) or (ry <= 0) then begin
   exit;
  end;
  sc:= gcscale(gc.handle);
  h:= sc div 2;
  rx:= rx * sc;                           // device pixels from here
  ry:= ry * sc;
  cx0:= (origin.x + x) * sc + h;
  cy0:= (origin.y + y) * sc + h;
  SDL_SetRenderDrawColor(gc.handle,fgrgb.red,fgrgb.green,fgrgb.blue,
                                                           255-fgrgb.res);
  for yy:= -ry to ry do begin
   d:= 1.0 - (yy*yy)/(ry*ry);
   if d < 0 then begin
    d:= 0;
   end;
   hw:= round(rx*sqrt(d));
   rect1.x:= cx0 - hw;
   rect1.y:= cy0 + yy;
   rect1.w:= 2*hw + 1;
   rect1.h:= 1;
   SDL_RenderFillRect(gc.handle,@rect1);
  end;
  SDL_CheckError('fillellipse');
 end;
end;

procedure getarcinfo(const info: drawinfoty;
                    out xstart,ystart,xend,yend: integer);
var
 stopang: real;
begin
 with info,arc,rect^ do begin
  stopang:= (startang+extentang);
  xstart:= (round(cos(startang)*cx) div 2) + x + origin.x;
  ystart:= (round(-sin(startang)*cy) div 2) + y + origin.y;
  xend:= (round(cos(stopang)*cx) div 2) + x + origin.x;
  yend:= (round(-sin(stopang)*cy) div 2) + y + origin.y;
 end;
end;



procedure gdi_fillrect(var drawinfo: drawinfoty);
var
 rect1,rect2: SDL_Rect;
 buf: array of longword;
 xx,yy,x0,y0,x1,y1,w,h,outw,outh,sc: integer;
 p,xormask: longword;
begin
 with drawinfo do begin
  sc:= gcscale(gc.handle);

  if (currentrop = rop_xor) and (ropgc = gc.handle) then begin
   // xor rectangle. With a brush: dotted frame (focus rectangle), every
   // second logical pixel is inverted. Without a brush: all pixels are
   // xored with the foreground color (frames of the form designer).
   // x0.. are logical pixels, the buffer holds device pixels
   if df_brush in gc.drawingflags then begin
    xormask:= $00FFFFFF;
   end
   else begin
    xormask:= (longword(fgrgb.red) shl 16) or (longword(fgrgb.green) shl 8) or
                                                       longword(fgrgb.blue);
   end;
   outw:= 0;
   outh:= 0;
   SDL_GetRendererOutputSize(gc.handle,@outw,@outh);
   outw:= outw div sc;
   outh:= outh div sc;
   x0:= rect.rect^.x + origin.x;
   y0:= rect.rect^.y + origin.y;
   x1:= x0 + rect.rect^.cx;
   y1:= y0 + rect.rect^.cy;
   if x0 < 0 then begin
    x0:= 0;
   end;
   if y0 < 0 then begin
    y0:= 0;
   end;
   if x1 > outw then begin
    x1:= outw;
   end;
   if y1 > outh then begin
    y1:= outh;
   end;
   w:= x1 - x0;
   h:= y1 - y0;
   if (w > 0) and (h > 0) then begin
    rect1.x:= x0 * sc;
    rect1.y:= y0 * sc;
    rect1.w:= w * sc;
    rect1.h:= h * sc;
    setlength(buf,rect1.w*rect1.h);
    SDL_RenderReadPixels(gc.handle,@rect1,$16362004,@buf[0],rect1.w*4);
    for yy:= 0 to h-1 do begin
     for xx:= 0 to w-1 do begin
      if (not (df_brush in gc.drawingflags)) or
                              (((x0+xx+y0+yy) and 1) = 0) then begin
       p:= buf[yy*sc*rect1.w+xx*sc] xor xormask;
       SDL_SetRenderDrawColor(gc.handle,(p shr 16) and $FF,(p shr 8) and $FF,
                                                           p and $FF,255);
       if sc = 1 then begin
        SDL_RenderDrawPoint(gc.handle,x0+xx,y0+yy);
       end
       else begin
        rect2.x:= (x0+xx) * sc;
        rect2.y:= (y0+yy) * sc;
        rect2.w:= sc;
        rect2.h:= sc;
        SDL_RenderFillRect(gc.handle,@rect2);
       end;
      end;
     end;
    end;
   end;
   SDL_CheckError('fillrect xor');
   if not (df_brush in gc.drawingflags) and
        not (df_canvasispixmap in gc.drawingflags) then begin
    //xor frames of the form designer are drawn outside of paint cycles
    //and must be shown at once
    gdi_endpaint(drawinfo);
   end;
   exit;
  end;

  rect1.x:= (rect.rect^.x + origin.x) * sc;
  rect1.y:= (rect.rect^.y + origin.y) * sc;
  rect1.w:= rect.rect^.cx * sc;
  rect1.h:= rect.rect^.cy * sc;
  SDL_SetRenderDrawColor(gc.handle,fgrgb.red,fgrgb.green,fgrgb.blue,255-fgrgb.res);
  SDL_RenderFillRect(gc.handle,@rect1);
  SDL_CheckError('SDL_RenderFillRect');
 end;
end;

procedure gdi_getfont(var drawinfo: drawinfoty);
begin
{$ifdef sdl8x8font}
 with drawinfo.getfont,fontdata^ do begin
  font:= 1;
  fonthighres:= 0;
  basefont:= 1;
  ascent:= 7;
  descent:= 1;
  linespacing:= 8;
  realheight:= 8;
  caretshift:= 0;
  linewidth:= 1;
 end;
 drawinfo.getfont.ok:= true;
{$else}
 fontcache.getfont(drawinfo);
{$endif}
end;

procedure gdi_freefontdata(var drawinfo: drawinfoty);
begin
{$ifndef sdl8x8font}
 if ffontcache <> nil then begin
  fontcache.freefontdata(drawinfo);
 end;
{$endif}
end;

procedure gdi_gettext16width(var drawinfo: drawinfoty);
begin
{$ifdef sdl8x8font}
 drawinfo.gettext16width.result:= drawinfo.gettext16width.count * 8;
{$else}
 fontcache.gettext16width(drawinfo);
{$endif}
end;

procedure gdi_getchar16widths(var drawinfo: drawinfoty);
{$ifdef sdl8x8font}
var
 int1: integer;
 po1: pinteger;
{$endif}
begin
{$ifdef sdl8x8font}
 with drawinfo.getchar16widths do begin
  po1:= resultpo;
  for int1:= 0 to count-1 do begin
   po1^:= 8;
   inc(po1);
  end;
 end;
{$else}
 fontcache.getchar16widths(drawinfo);
{$endif}
end;

procedure gdi_getfontmetrics(var drawinfo: drawinfoty);
begin
{$ifdef sdl8x8font}
 with drawinfo.getfontmetrics.resultpo^ do begin
  leftbearing:= 0;
  width:= 8;
  rightbearing:= 0;
  sum:= 8;
 end;
{$else}
 fontcache.getfontmetrics(drawinfo);
{$endif}
end;

procedure gdi_drawstring16(var drawinfo: drawinfoty);
{$ifdef sdl8x8font}
var
 s: ansistring;
 i,c: integer;
 ptext: pwidechar;
 rect1: SDL_Rect;
{$endif}
begin
{$ifdef sdl8x8font}
 with drawinfo, text16pos do begin
  if count > 0 then begin
   if df_opaque in gc.drawingflags then begin
    rect1.x:= pos^.x + origin.x;
    rect1.y:= pos^.y + origin.y - 7;
    rect1.w:= count * 8;
    rect1.h:= 8;
    SDL_SetRenderDrawBlendMode(gc.handle,SDL_BLENDMODE_NONE);
    SDL_SetRenderDrawColor(gc.handle,bgrgb.red,bgrgb.green,bgrgb.blue,
                                                           255 - bgrgb.res);
    SDL_RenderFillRect(gc.handle,@rect1);
   end;
   setlength(s,count);
   ptext:= pwidechar(text);
   for i:= 0 to count-1 do begin
    c:= ord(ptext[i]);
    if c > 127 then c:= ord('?');
    s[i+1]:= char(c);
   end;
   stringRGBA(gc.handle,pos^.x + origin.x,pos^.y + origin.y - 7,pchar(s),
              fgrgb.red,fgrgb.green,fgrgb.blue,255 - fgrgb.res);
  end;
 end;
{$else}
 if drawinfo.gc.platformdata[0] <> nil then begin
  fontcache.drawstring16(drawinfo,fontty(ptruint(drawinfo.gc.platformdata[0])));
 end;
{$endif}
 SDL_CheckError('drawstring16');
end;


procedure gdi_drawarc(var drawinfo: drawinfoty);
var
 i,n,rx,ry,rr,lwidth,sc,h: integer;
 cxd,cyd,rxd,ryd: integer;
 ang,step: real;
 rgb: rgbtriplety;
 xa,ya,xb,yb: integer;
begin
 with drawinfo,arc,rect^ do begin
  rx:= cx div 2;
  ry:= cy div 2;
  if (rx <= 0) or (ry <= 0) then begin
   exit;
  end;
  sc:= gcscale(gc.handle);
  h:= sc div 2;
  cxd:= (origin.x + x) * sc + h;          // device pixels
  cyd:= (origin.y + y) * sc + h;
  rxd:= rx * sc;
  ryd:= ry * sc;
  if rxd > ryd then begin
   rr:= rxd;
  end
  else begin
   rr:= ryd;
  end;
  rgb:= colortorgb(acolorforeground);
  lwidth:= (gcvalues^.lineinfo.width + linewidthroundvalue) shr linewidthshift;
  if lwidth < 1 then begin
   lwidth:= 1;
  end;
  lwidth:= lwidth * sc;
  n:= round(abs(extentang)*rr/2) + 4;     // about 2 pixels per segment
  if n > 720 then begin
   n:= 720;
  end;
  step:= extentang/n;
  xa:= cxd + round(cos(startang)*rxd);
  ya:= cyd - round(sin(startang)*ryd);
  for i:= 1 to n do begin
   ang:= startang + i*step;
   xb:= cxd + round(cos(ang)*rxd);
   yb:= cyd - round(sin(ang)*ryd);
   drawlinedev(gc.handle,xa,ya,xb,yb,lwidth,rgb);
   xa:= xb;
   ya:= yb;
  end;
  SDL_CheckError('drawarc');
 end;
end;

procedure fillpointsdev(renderer: SDL_Renderer;
                          const pts: array of pointty; n: integer);
          //device pixel coordinates, origin already added
var
 i,j,yy,miny,maxy,cnt,tmp,k: integer;
 y1,y2,x1,x2: integer;
 xs: array of integer;
 rect1: SDL_Rect;
begin
 if n < 3 then begin
  exit;
 end;
 miny:= pts[0].y;
 maxy:= miny;
 for i:= 1 to n-1 do begin
  if pts[i].y < miny then begin
   miny:= pts[i].y;
  end;
  if pts[i].y > maxy then begin
   maxy:= pts[i].y;
  end;
 end;
 SDL_SetRenderDrawColor(renderer,fgrgb.red,fgrgb.green,fgrgb.blue,255-fgrgb.res);
 setlength(xs,n);
 for yy:= miny to maxy do begin
  cnt:= 0;
  j:= n-1;
  for i:= 0 to n-1 do begin
   y1:= pts[j].y;
   y2:= pts[i].y;
   x1:= pts[j].x;
   x2:= pts[i].x;
   if ((y1 <= yy) and (y2 > yy)) or ((y2 <= yy) and (y1 > yy)) then begin
    xs[cnt]:= x1 + ((yy - y1) * (x2 - x1)) div (y2 - y1);
    inc(cnt);
   end;
   j:= i;
  end;
  for i:= 1 to cnt-1 do begin       // insertion sort of the crossings
   tmp:= xs[i];
   k:= i-1;
   while (k >= 0) and (xs[k] > tmp) do begin
    xs[k+1]:= xs[k];
    dec(k);
   end;
   xs[k+1]:= tmp;
  end;
  i:= 0;
  while i+1 < cnt do begin
   rect1.x:= xs[i];
   rect1.y:= yy;
   rect1.w:= xs[i+1] - xs[i] + 1;
   rect1.h:= 1;
   SDL_RenderFillRect(renderer,@rect1);
   inc(i,2);
  end;
 end;
 SDL_CheckError('fillpoints');
end;



procedure gdi_fillarc(var drawinfo: drawinfoty);
var
 i,n,rx,ry,rr,first,total,sc,h: integer;
 cxd,cyd,rxd,ryd: integer;
 ang,step: real;
 pts: array of pointty;
begin
 with drawinfo,arc,rect^ do begin
  rx:= cx div 2;
  ry:= cy div 2;
  if (rx <= 0) or (ry <= 0) then begin
   exit;
  end;
  sc:= gcscale(gc.handle);
  h:= sc div 2;
  cxd:= (origin.x + x) * sc + h;          // device pixels
  cyd:= (origin.y + y) * sc + h;
  rxd:= rx * sc;
  ryd:= ry * sc;
  if rxd > ryd then begin
   rr:= rxd;
  end
  else begin
   rr:= ryd;
  end;
  n:= round(abs(extentang)*rr/2) + 4;     // about 2 pixels per segment
  if n > 720 then begin
   n:= 720;
  end;
  step:= extentang/n;
  if pieslice then begin
   first:= 1;                             // pts[0] is the center
   total:= n+2;
   setlength(pts,total);
   pts[0].x:= cxd;
   pts[0].y:= cyd;
  end
  else begin
   first:= 0;                             // chord: arc points only
   total:= n+1;
   setlength(pts,total);
  end;
  for i:= 0 to n do begin
   ang:= startang + i*step;
   pts[first+i].x:= cxd + round(cos(ang)*rxd);
   pts[first+i].y:= cyd - round(sin(ang)*ryd);
  end;
  fillpointsdev(gc.handle,pts,total);
  SDL_CheckError('fillarc');
 end;
end;

procedure gdi_fillpolygon(var drawinfo: drawinfoty);
var
 pts: array of pointty;
 i,sc,h: integer;
 pp: ppointaty;
begin
 with drawinfo do begin
  if points.count < 3 then begin
   exit;
  end;
  sc:= gcscale(gc.handle);
  h:= sc div 2;
  pp:= ppointaty(points.points);
  setlength(pts,points.count);
  for i:= 0 to points.count-1 do begin
   pts[i].x:= (pp^[i].x + origin.x) * sc + h;      // device pixels
   pts[i].y:= (pp^[i].y + origin.y) * sc + h;
  end;
  fillpointsdev(gc.handle,pts,points.count);
 end;
end;

var
 invertblend: cardinal;


function monoglyphcolor(const acolor: colorty): colorty;
//X11 shows the mono glyphs (expander boxes, button glyphs) dark: the
//foreground cl_transparent (normal rows) and cl_active (focused row, it has
//the same light grey as the row background) must not be drawn light.
begin
 if (acolor = cl_transparent) or (acolor = cl_active) then begin
  result:= cl_black;
 end
 else begin
  result:= acolor;
 end;
end;



procedure gdi_copyarea(var drawinfo: drawinfoty);
var
 rect1,rect2,rect3: SDL_rect;
 atexture: SDL_Texture;
 asurface,msurface,dsurface,xsurface: PSDL_Surface;
 sp,mp,dp,dsp,xp: CSDL_Surface;
 p,pm,pd,pn: PLongword;
 x,y: integer;
 mono,destmono,usekey: boolean;
 fgpix,bgpix,keycolor,alpha,srcpix: longword;
 rgbcolor1,rgbcolor2: rgbtriplety;
 sc,sc1: integer;
 samesize: boolean;
begin
 sc:= gcscale(drawinfo.gc.handle);
 with drawinfo,copyarea,gcvalues^ do begin
  rect1.x:= sourcerect^.x;
  rect1.y:= sourcerect^.y;
  rect1.w:= sourcerect^.cx;
  rect1.h:= sourcerect^.cy;
  rect2.x:= destrect^.x;
  rect2.y:= destrect^.y;
  rect2.w:= destrect^.cx;
  rect2.h:= destrect^.cy;

  if sdldebug then begin
   write('copyarea src ',rect1.x,',',rect1.y,' ',rect1.w,'x',rect1.h,
          ' dest ',rect2.x,',',rect2.y,' ',rect2.w,'x',rect2.h,
          ' srcpixmap=',
          df_canvasispixmap in tcanvas1(source).fdrawinfo.gc.drawingflags,
          ' dstpixmap=',df_canvasispixmap in drawinfo.gc.drawingflags,
          ' srcmono=',ismonopixmap(tcanvas1(source).fdrawinfo.paintdevice),
          ' mask=',drawinfo.copyarea.mask <> nil);
   if drawinfo.copyarea.mask <> nil then begin
    write(' maskkind=',ord(drawinfo.copyarea.mask.kind));
   end;
   writeln(' copymode=',ord(drawinfo.copyarea.copymode),' transp=$',
           inttohex(longword(drawinfo.copyarea.transparentcolor),8),
           ' opaque=',df_opaque in drawinfo.gc.drawingflags,' fg=$',
           inttohex(longword(drawinfo.acolorforeground),8),' bg=$',
           inttohex(longword(drawinfo.acolorbackground),8));
   flush(system.output);
  end;

  if not (df_canvasispixmap in tcanvas1(source).fdrawinfo.gc.drawingflags) then begin
   //source is a window: only used to save the background of the caret
   if (df_canvasispixmap in drawinfo.gc.drawingflags) then begin
    sc1:= gcscale(tcanvas1(source).fdrawinfo.gc.handle);
    if sc1 = 1 then begin
     dsp:= CSDL_Surface(ptruint(drawinfo.paintdevice));
     SDL_RenderReadPixels(tcanvas1(source).fdrawinfo.gc.handle,@rect1,$16362004,
          pointer(ptruint(dsp^.pixels) + ptruint(rect2.y*dsp^.pitch + rect2.x*4)),
          dsp^.pitch);
    end
    else begin
     if (sc1 > 1) and (rect1.w > 0) and (rect1.h > 0) then begin
      //HiDPI: the window is in device pixels, the pixmap in logical ones
      rect3.x:= rect1.x * sc1;
      rect3.y:= rect1.y * sc1;
      rect3.w:= rect1.w * sc1;
      rect3.h:= rect1.h * sc1;
      dsurface:= SDL_CreateRGBSurface(0,rect3.w,rect3.h,32,
                        $00FF0000,$0000FF00,$000000FF,$FF000000);
      dp:= CSDL_Surface(ptruint(dsurface));
      SDL_RenderReadPixels(tcanvas1(source).fdrawinfo.gc.handle,@rect3,
                                    $16362004,dp^.pixels,dp^.pitch);
      dsp:= CSDL_Surface(ptruint(drawinfo.paintdevice));
      for y:= 0 to rect1.h-1 do begin
       p:= PLongword(ptruint(dsp^.pixels) +
                     ptruint((rect2.y+y)*dsp^.pitch + rect2.x*4));
       for x:= 0 to rect1.w-1 do begin
        p^:= PLongword(ptruint(dp^.pixels) +
                  ptruint((y*sc1)*dp^.pitch + (x*sc1)*4))^;
        inc(p);
       end;
      end;
      SDL_FreeSurface(dsurface);
     end;
    end;
   end;
   exit;
  end;

  if (rect1.w <= 0) or (rect1.h <= 0) or (rect2.w <= 0) or (rect2.h <= 0) then begin
   exit;
  end;

  mono:= ismonopixmap(tcanvas1(source).fdrawinfo.paintdevice);
  destmono:= (df_canvasispixmap in drawinfo.gc.drawingflags) and
                                         ismonopixmap(drawinfo.paintdevice);
  //color key: pixels of this color are transparent (0 = not used)
  keycolor:= longword(drawinfo.copyarea.transparentcolor) and $00FFFFFF;
  usekey:= keycolor <> 0;

  // surface at the SOURCE size: SDL_RenderCopy scales it to rect2
  asurface:= SDL_CreateRGBSurface(0,rect1.w,rect1.h,32,
                       $00FF0000,$0000FF00,$000000FF,$FF000000);
  SDL_unlockSurface(tcanvas1(source).fdrawinfo.paintdevice);
  SDL_unlockSurface(asurface);
  SDL_SetSurfaceBlendMode(tcanvas1(source).fdrawinfo.paintdevice,
                                                    SDL_BLENDMODE_NONE);
  SDL_UpperBlit(tcanvas1(source).fdrawinfo.paintdevice,@rect1,asurface,nil);
  sp:= CSDL_Surface(ptruint(asurface));

  if mono then begin
   // colors requested by MSEgui for this copy (may be symbolic colors)
   rgbcolor1:= colortorgb(monoglyphcolor(drawinfo.acolorforeground));
   rgbcolor2:= colortorgb(drawinfo.acolorbackground);
   fgpix:= $FF000000 or (longword(rgbcolor1.red) shl 16) or
                        (longword(rgbcolor1.green) shl 8) or rgbcolor1.blue;
   bgpix:= $FF000000 or (longword(rgbcolor2.red) shl 16) or
                        (longword(rgbcolor2.green) shl 8) or rgbcolor2.blue;
   for y:= 0 to sp^.h-1 do begin
    p:= PLongword(ptruint(sp^.pixels) + ptruint(y*sp^.pitch));
    for x:= 0 to sp^.w-1 do begin
     if (p^ and $00FFFFFF) <> 0 then begin
      p^:= fgpix;
     end
     else if df_opaque in drawinfo.gc.drawingflags then begin
      p^:= bgpix;
     end
     else begin
      p^:= 0;
     end;
     inc(p);
    end;
   end;
  end
  else if (drawinfo.copyarea.mask = nil) and destmono then begin
   //color -> monochrome like X11 (tmaskedbitmap.checkmask): the pixels of
   //the transparent color (black if none) become 0, all others 1. The
   //colors must not be copied.
   for y:= 0 to sp^.h-1 do begin
    p:= PLongword(ptruint(sp^.pixels) + ptruint(y*sp^.pitch));
    for x:= 0 to sp^.w-1 do begin
     if (p^ and $00FFFFFF) = keycolor then begin
      p^:= $FF000000;
     end
     else begin
      p^:= $FFFFFFFF;
     end;
     inc(p);
    end;
   end;
  end
  else if drawinfo.copyarea.mask <> nil then begin
   msurface:= SDL_CreateRGBSurface(0,rect1.w,rect1.h,32,
                        $00FF0000,$0000FF00,$000000FF,$FF000000);
   SDL_unlockSurface(drawinfo.copyarea.mask.handle);
   SDL_unlockSurface(msurface);
   SDL_SetSurfaceBlendMode(drawinfo.copyarea.mask.handle,SDL_BLENDMODE_NONE);
   SDL_UpperBlit(drawinfo.copyarea.mask.handle,@rect1,msurface,nil);
   mp:= CSDL_Surface(ptruint(msurface));
   for y:= 0 to sp^.h-1 do begin
    p:= PLongword(ptruint(sp^.pixels) + ptruint(y*sp^.pitch));
    pm:= PLongword(ptruint(mp^.pixels) + ptruint(y*mp^.pitch));
    for x:= 0 to sp^.w-1 do begin
     alpha:= pm^ and $FF;               //gray mask = alpha, mono mask = 0/255
     if usekey and ((p^ and $00FFFFFF) = keycolor) then begin
      p^:= 0;
     end
     else begin
      if alpha = 255 then begin
       p^:= p^ or $FF000000;
      end
      else begin
       p^:= (p^ and $00FFFFFF) or (alpha shl 24);
      end;
     end;
     inc(p);
     inc(pm);
    end;
   end;
   SDL_FreeSurface(msurface);
  end
  else begin
   for y:= 0 to sp^.h-1 do begin
    p:= PLongword(ptruint(sp^.pixels) + ptruint(y*sp^.pitch));
    for x:= 0 to sp^.w-1 do begin
     if usekey and ((p^ and $00FFFFFF) = keycolor) then begin
      p^:= 0;
     end
     else begin
      p^:= p^ or $FF000000;
     end;
     inc(p);
    end;
   end;
  end;

  if (sc = 1) and (drawinfo.copyarea.copymode = rop_xor) and
              (rect1.w = rect2.w) and (rect1.h = rect2.h) then begin
   dsurface:= SDL_CreateRGBSurface(0,rect2.w,rect2.h,32,
                        $00FF0000,$0000FF00,$000000FF,$FF000000);
   dp:= CSDL_Surface(ptruint(dsurface));
   SDL_RenderReadPixels(drawinfo.gc.handle,@rect2,$16362004,dp^.pixels,dp^.pitch);
   for y:= 0 to sp^.h-1 do begin
    p:= PLongword(ptruint(sp^.pixels) + ptruint(y*sp^.pitch));
    pd:= PLongword(ptruint(dp^.pixels) + ptruint(y*dp^.pitch));
    for x:= 0 to sp^.w-1 do begin
     p^:= ((p^ xor pd^) and $00FFFFFF) or $FF000000;
     inc(p);
     inc(pd);
    end;
   end;
   SDL_FreeSurface(dsurface);
  end
  else begin
   if (sc > 1) and (drawinfo.copyarea.copymode = rop_xor) and
               (rect1.w = rect2.w) and (rect1.h = rect2.h) then begin
    //HiDPI: XOR at device resolution, the source pixels are repeated sc times
    rect3.x:= rect2.x * sc;
    rect3.y:= rect2.y * sc;
    rect3.w:= rect2.w * sc;
    rect3.h:= rect2.h * sc;
    dsurface:= SDL_CreateRGBSurface(0,rect3.w,rect3.h,32,
                        $00FF0000,$0000FF00,$000000FF,$FF000000);
    dp:= CSDL_Surface(ptruint(dsurface));
    SDL_RenderReadPixels(drawinfo.gc.handle,@rect3,$16362004,dp^.pixels,
                                                                   dp^.pitch);
    xsurface:= SDL_CreateRGBSurface(0,rect3.w,rect3.h,32,
                        $00FF0000,$0000FF00,$000000FF,$FF000000);
    xp:= CSDL_Surface(ptruint(xsurface));
    for y:= 0 to rect3.h-1 do begin
     pd:= PLongword(ptruint(dp^.pixels) + ptruint(y*dp^.pitch));
     pn:= PLongword(ptruint(xp^.pixels) + ptruint(y*xp^.pitch));
     for x:= 0 to rect3.w-1 do begin
      srcpix:= PLongword(ptruint(sp^.pixels) +
                   ptruint((y div sc)*sp^.pitch + (x div sc)*4))^;
      pn^:= ((srcpix xor pd^) and $00FFFFFF) or $FF000000;
      inc(pd);
      inc(pn);
     end;
    end;
    SDL_FreeSurface(dsurface);
    SDL_FreeSurface(asurface);
    asurface:= xsurface;                //device sized, copied 1:1 below
    sp:= xp;
   end;
  end;

  samesize:= (rect1.w = rect2.w) and (rect1.h = rect2.h);
  if sc > 1 then begin                  //destination in device pixels
   rect2.x:= rect2.x * sc;
   rect2.y:= rect2.y * sc;
   rect2.w:= rect2.w * sc;
   rect2.h:= rect2.h * sc;
  end;
  atexture:= SDL_CreateTextureFromSurface(drawinfo.gc.handle,asurface);
  if atexture<>0 then begin
   SDL_SetTextureBlendMode(atexture,SDL_BLENDMODE_BLEND);
{$ifdef usesdl3}
   if (sc > 1) and samesize then begin   //crisp pixel doubling
    x3_settexturenearest(pointer(ptruint(atexture)));
   end;
{$endif}
   SDL_RenderCopy(drawinfo.gc.handle, atexture, nil, @rect2);
   if (rect2.w <= 2*sc) and (rect2.h > 8*sc) and
        not (df_canvasispixmap in drawinfo.gc.drawingflags) then begin
    //thin and tall copy to a window outside of a paint cycle: the text caret.
    //The back buffer must be copied to the window, SDL_RenderPresent of the
    //back buffer renderer does not show anything.
    gdi_endpaint(drawinfo);
   end;
  end;
  SDL_DestroyTexture(atexture);
  SDL_FreeSurface(asurface);
 end;
end;



procedure gdi_getimage(var drawinfo: drawinfoty); //gdifunc
begin
 //dummy
end;

procedure gdi_fonthasglyph(var drawinfo: drawinfoty);
begin
 with drawinfo,fonthasglyph do begin
  hasglyph:= true;
 end;
end;

{var
 defaultfontinfo: logfont;
type
 charsetinfoty = record
  name: string;
  code: integer;
 end;
 charsetinfoaty = array[0..18] of charsetinfoty;

const
 charsets: charsetinfoaty = (
  (name: 'ANSI'; code: 0),
  (name: 'DEFAULT'; code: 1),
  (name: 'SYMBOL'; code: 2),
  (name: 'SHIFTJIS'; code: $80),
  (name: 'HANGEUL'; code: 129),
  (name: 'GB2312'; code: 134),
  (name: 'CHINESEBIG5'; code: 136),
  (name: 'OEM'; code: 255),
  (name: 'JOHAB'; code: 130),
  (name: 'HEBREW'; code: 177),
  (name: 'ARABIC'; code: 178),
  (name: 'GREEK'; code: 161),
  (name: 'TURKISH'; code: 162),
  (name: 'VIETNAMESE'; code: 163),
  (name: 'THAI'; code: 222),
  (name: 'EASTEUROPE'; code: 238),
  (name: 'RUSSIAN'; code: 204),
  (name: 'MAC'; code: 77),
  (name: 'BALTIC'; code: 186));}

type
 pboolean = ^boolean;


procedure sdlinitdefaultfont;
begin
end;

procedure gdi_getfonthighres(var drawinfo: drawinfoty);
begin
end;

procedure init;
begin
end;

procedure deinit;
begin
end;

const
 gdifunctions: gdifunctionaty = (
   {$ifdef FPC}@{$endif}gdi_creategc,
   {$ifdef FPC}@{$endif}gdi_destroygc,
   {$ifdef FPC}@{$endif}gdi_changegc,
   {$ifdef FPC}@{$endif}gdi_createpixmap,
   {$ifdef FPC}@{$endif}gdi_pixmaptoimage,
   {$ifdef FPC}@{$endif}gdi_imagetopixmap,
   {$ifdef FPC}@{$endif}gdi_getcanvasclass,
   {$ifdef FPC}@{$endif}gdi_endpaint,
   {$ifdef FPC}@{$endif}gdi_flush,
   {$ifdef FPC}@{$endif}gdi_movewindowrect,
   {$ifdef FPC}@{$endif}gdi_drawlines,
   {$ifdef FPC}@{$endif}gdi_drawlinesegments,
   {$ifdef FPC}@{$endif}gdi_drawellipse,
   {$ifdef FPC}@{$endif}gdi_drawarc,
   {$ifdef FPC}@{$endif}gdi_fillrect,
   {$ifdef FPC}@{$endif}gdi_fillelipse,
   {$ifdef FPC}@{$endif}gdi_fillarc,
   {$ifdef FPC}@{$endif}gdi_fillpolygon,
//   {$ifdef FPC}@{$endif}gdi_drawstring,
   {$ifdef FPC}@{$endif}gdi_drawstring16,
   {$ifdef FPC}@{$endif}gdi_setcliporigin,
   {$ifdef FPC}@{$endif}msegenericgdi.gdi_createemptyregion,
   {$ifdef FPC}@{$endif}msegenericgdi.gdi_createrectregion,
   {$ifdef FPC}@{$endif}msegenericgdi.gdi_createrectsregion,
   {$ifdef FPC}@{$endif}msegenericgdi.gdi_destroyregion,
   {$ifdef FPC}@{$endif}msegenericgdi.gdi_copyregion,
   {$ifdef FPC}@{$endif}msegenericgdi.gdi_moveregion,
   {$ifdef FPC}@{$endif}msegenericgdi.gdi_regionisempty,
   {$ifdef FPC}@{$endif}msegenericgdi.gdi_regionclipbox,
   {$ifdef FPC}@{$endif}msegenericgdi.gdi_regsubrect,
   {$ifdef FPC}@{$endif}msegenericgdi.gdi_regsubregion,
   {$ifdef FPC}@{$endif}msegenericgdi.gdi_regaddrect,
   {$ifdef FPC}@{$endif}msegenericgdi.gdi_regaddregion,
   {$ifdef FPC}@{$endif}msegenericgdi.gdi_regintersectrect,
   {$ifdef FPC}@{$endif}msegenericgdi.gdi_regintersectregion,
   {$ifdef FPC}@{$endif}gdi_copyarea,
   {$ifdef FPC}@{$endif}gdi_getimage,
   {$ifdef FPC}@{$endif}gdi_fonthasglyph,
   {$ifdef FPC}@{$endif}gdi_getfont,
   {$ifdef FPC}@{$endif}gdi_getfonthighres,
   {$ifdef FPC}@{$endif}gdi_freefontdata,
   {$ifdef FPC}@{$endif}gdi_gettext16width,
   {$ifdef FPC}@{$endif}gdi_getchar16widths,
   {$ifdef FPC}@{$endif}gdi_getfontmetrics
);

//var
// gdinumber: integer;

function sdlgetgdifuncs: pgdifunctionaty;
begin
 result:= @gdifunctions;
end;
{
function sdlgetgdinum: integer;
begin
 result:= gdinumber;
end;

initialization
 gdinumber:= registergdi(sdlgetgdifuncs);
}

initialization
 fgrgb.red:= 0;   fgrgb.green:= 0;   fgrgb.blue:= 0;   fgrgb.res:= 0;
 bgrgb.red:= 255; bgrgb.green:= 255; bgrgb.blue:= 255; bgrgb.res:= 0;
end.
