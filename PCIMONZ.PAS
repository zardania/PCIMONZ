Program Pcimon;

uses dutils, pci, dos, crt, WinDos;

procedure DrawPanel;
var x, y, i: integer;
begin
  TextBackground(LightGray);
  TextColor(Blue);

  for y := 6 to 14 do
  begin
    GotoXY(1, y);
    for x := 1 to 80 do
      Write(' ');
  end;

  GotoXY(7, 7);
  writeln('                      Поступающая информация');
  GotoXY(7, 12);
  writeln('      Нажмите любую клавишу, чтобы начать или Esc, чтобы выйти.');
  GotoXY(7, 9);
  writeln('1 канал  2 канал  3 канал  Прерывание');

  TextColor(Yellow);
  TextBackground(Blue);
  GotoXY(1, 1);
  writeln('                      pcimon 0.1 (c) Egorjev-Zardania.2026');

  TextColor(LightGray);
  TextBackground(Blue);
  GotoXY(1, 5);
  write(#201);
  for i:= 2 to 79 do write(#205);
  write(#187);
  GotoXY(1, 14);
  write(#200);
  for i:= 2 to 79 do write(#205);
  write(#188);
  GotoXY(1,6);
  for i:= 6 to 13 do
  begin
     GotoXY(1, i);
     write(#186);
     GotoXY(80, i);
     write(#186);
  end;
end;

procedure ShowStatusLine(s: string);
begin
  TextColor(Black);
  TextBackground(LightGray);
  GotoXY(7, 10);     { ╤Б╤В╤А╨╛╨║╨░ ╨▓╨╜╤Г╤В╤А╨╕ ╨┐╨░╨╜╨╡╨╗╨╕ }
  ClrEol;
  Write(s);
end;

Var DeviceID,VendorID:word;         { PCI-BUS USB Device }
    BusNumber,FunctionNumber:Byte;  { PCI-BUS Address    }
    Description:string;             { PCI-BUS Ddevice Description }
    Interupt,Int_1733_3,BoardID: Byte;
    BaseAddress:Word;
    OldData1733: Procedure;
    IntCount, SkipData, IntFor: LongInt;
    Flog: text;

    { Helpers }
    i: integer;
    res: byte;
    r: char;
    Regs: TRegisters;

    Bid1733: array [0..4] of word; {Base address PCI 1733}
    Bid1734: array [0..3] of word; {Base address PCI 1733}
    int1733: Byte; {Vector Int 1733}
    int1734: Byte; {Vector Int 1734}

    Buf0: array [1..256,1..4] of byte; {Data buffer 1733.1}
    Buf1: array [1..256,1..4] of byte; {Data buffer 1733.2}
    Buf2: array [1..256,1..4] of byte; {Data buffer 1733.3}
    Buf3: array [1..256,1..4] of byte; {Data buffer 1733.4}

    ZBuf0: array [1..256,1..4] of byte; {Data buffer 1733.1}
    ZBuf1: array [1..256,1..4] of byte; {Data buffer 1733.2}
    ZBuf2: array [1..256,1..4] of byte; {Data buffer 1733.3}
    ZBuf3: array [1..256,1..4] of byte; {Data buffer 1733.4}

    TrigBuf,  TransferMarker: Boolean;
    RecordMarker: word;

{ Disable interrupts }
procedure disable;
    begin
        asm
            CLI
        end;
    end; {disable}

{ Enable interrupts }
procedure enable;
    begin
        asm
            STI
        end;
    end; {enable}

function IRQVect(HardwareIRQ:byte):byte;
begin
  if HardwareIRQ < 8 then
    IRQVect:=HardwareIRQ+$8
  else
    IRQVect:=HardwareIRQ+$70-8;
end;

{Finde PCI 1733, 1734}
procedure find_PCI_1733_1734(pci_hibus:shortint);
var
  bus, deviceid, func, index, info: byte;
  infotbl: array [0..60] of byte;
begin
    GotoXY(1, 15);
    for bus:=0 to pci_hibus do		{ fix bugs for 440LX chipset, 2 PCI buses, AGP=1 bus! }
    begin
      for deviceid:=0 to 31 do
      begin
	for func:=0 to 7 do
	begin
	  index:=0;
	  repeat
	    info:=lookup_bios(deviceid,func,bus,index);
            infotbl[index]:=info;
	    inc(index);
{don't try to read cfg-space of non-existant devices: hangs some chipsets!}
	    if index=2 then if (infotbl[0]=$ff) and (infotbl[1]=$ff) then index:=61;
            if index=3 then begin
              if (hexs8(infotbl[3])+hexs8(infotbl[2])<>'1733') and
                 (hexs8(infotbl[1])+hexs8(infotbl[0])<>'13FE') then index:=61;
              if (hexs8(infotbl[3])+hexs8(infotbl[2])<>'1734') and
                 (hexs8(infotbl[1])+hexs8(infotbl[0])<>'13FE') then index:=61;
            end
	  until (index=61);
          {parse mas}
          if (hexs8(infotbl[3])+hexs8(infotbl[2])='1733') and
             (hexs8(infotbl[1])+hexs8(infotbl[0])='13FE') then begin
	    write('Bus:',bus);
            write({' DevID:',}' #1733');
            BaseAddress:=infotbl[25] shl 8 + (infotbl[24] and $FC);
            Interupt:=infotbl[60];
            BoardID:=port[BaseAddress+$4] and $0F;
            if BoardID=3 then begin
              int1733:=IRQVect(interupt);
              Int_1733_3:=interupt;
            end;
		    write(' BoardID: ', BoardID);
            write(' BaseAdrr: ', hexs16(BaseAddress));
            writeln(' IRQ: ', Interupt);
            Bid1733[BoardID]:=BaseAddress;
          end;
          if (hexs8(infotbl[3])+hexs8(infotbl[2])='1734') and
             (hexs8(infotbl[1])+hexs8(infotbl[0])='13FE') then begin
			write('Bus:',bus);
            write({' DevID:',}' #1734');
            BaseAddress:=infotbl[25] shl 8 + (infotbl[24] and $FC);
            Interupt:=infotbl[60];
            BoardID:=port[BaseAddress+$4] and $0F;
            if BoardID=3 then
              int1734:=IRQVect(interupt);
            write(' BoardID: ', BoardID);
            write(' BaseAdrr: ', hexs16(BaseAddress));
            writeln(' IRQ: ', Interupt);
            Bid1734[BoardID]:=BaseAddress;
          end;
{ If not multi-device device, then don't test for func 1-7 as some cards
incorrectly answer back on all 8 function numbers!!! S3 trio64, for example - stupid!  }
	  if (func=0) and (infotbl[$e] and $80=0) then func:=7;
	end;
      end;
    end;
end;

{$F+}
Procedure GetData1733; interrupt;
begin
     Port[Bid1733[3]+$8]:=$0;
     {writeln(hexs8(port[Bid1733[0]+$10]));}
  if (Port[Bid1733[3]+$10]) and $1 = 1 then begin
    Inc(IntCount);
    {if RecordMarker=257 then begin
      RecordMarker:=1;
      TrigBuf:=not TrigBuf;
      TransferMarker:=true;
    end;}

    If TrigBuf then begin
      Buf0[RecordMarker,4]:=port[Bid1733[0]+$0];
      Buf1[RecordMarker,4]:=port[Bid1733[1]+$0];
      Buf2[RecordMarker,4]:=port[Bid1733[2]+$0];
      Buf3[RecordMarker,4]:=port[Bid1733[3]+$0];

      Buf0[RecordMarker,3]:=port[Bid1733[0]+$1];
      Buf1[RecordMarker,3]:=port[Bid1733[1]+$1];
      Buf2[RecordMarker,3]:=port[Bid1733[2]+$1];
      Buf3[RecordMarker,3]:=port[Bid1733[3]+$1];

      Buf0[RecordMarker,2]:=port[Bid1733[0]+$2];
      Buf1[RecordMarker,2]:=port[Bid1733[1]+$2];
      Buf2[RecordMarker,2]:=port[Bid1733[2]+$2];
      Buf3[RecordMarker,2]:=port[Bid1733[3]+$2];

      Buf0[RecordMarker,1]:=port[Bid1733[0]+$3];
      Buf1[RecordMarker,1]:=port[Bid1733[1]+$3];
      Buf2[RecordMarker,1]:=port[Bid1733[2]+$3];
      Buf3[RecordMarker,1]:=port[Bid1733[3]+$3];
    end
    else begin
      ZBuf0[RecordMarker,4]:=port[Bid1733[0]+$0];
      ZBuf1[RecordMarker,4]:=port[Bid1733[1]+$0];
      ZBuf2[RecordMarker,4]:=port[Bid1733[2]+$0];
      ZBuf3[RecordMarker,4]:=port[Bid1733[3]+$0];

      ZBuf0[RecordMarker,3]:=port[Bid1733[0]+$1];
      ZBuf1[RecordMarker,3]:=port[Bid1733[1]+$1];
      ZBuf2[RecordMarker,3]:=port[Bid1733[2]+$1];
      ZBuf3[RecordMarker,3]:=port[Bid1733[3]+$1];

      ZBuf0[RecordMarker,2]:=port[Bid1733[0]+$2];
      ZBuf1[RecordMarker,2]:=port[Bid1733[1]+$2];
      ZBuf2[RecordMarker,2]:=port[Bid1733[2]+$2];
      ZBuf3[RecordMarker,2]:=port[Bid1733[3]+$2];

      ZBuf0[RecordMarker,1]:=port[Bid1733[0]+$3];
      ZBuf1[RecordMarker,1]:=port[Bid1733[1]+$3];
      ZBuf2[RecordMarker,1]:=port[Bid1733[2]+$3];
      ZBuf3[RecordMarker,1]:=port[Bid1733[3]+$3];
    end;
    Inc(RecordMarker);

    if RecordMarker=257 then begin
      RecordMarker:=1;
      TrigBuf:=not TrigBuf;
      TransferMarker:=true;
    end;

    Port[Bid1733[3]+$10]:=$1;
  end
  else Inc(IntFor);
  {inline($9C);}
  {OldData1733;}
  {writeln('INT A1: '+hexs8(Port[$A1]));}
  {writeln('>>'+ hexs(port[Bid1733[3]+$1]));}
  Port[Bid1733[3]+$8]:=$1;
  Port[$20]:=$20;
  if int1733 >= $70 then
    Port[$A0]:=$20;

end;
{$F-}

function LeadingZero(w : Word) : String;
var
  s : String;
begin
  Str(w:0,s);
  if Length(s) = 1 then
    s := '0' + s;
  LeadingZero := s;
end;

Procedure SetLogFile;
var
  yy, mm, dd, dow : Word;
  h, m, s, hund : Word;
begin
  GetDate(yy,mm,dd,dow);
  GetTime(h,m,s,hund);

  Assign(Flog,LeadingZero(mm)+LeadingZero(dd)+
              LeadingZero(h)+LeadingZero(m)+'.log');
  {$I-}
  Reset(Flog);
  {$I+}
  if IOResult = 0 then
    Append(Flog)
  else
    Rewrite(Flog);
end;

begin
  TextBackground(Blue);
  clrscr;
  DrawPanel;
  assign(output, '');rewrite(output);
  find_pci_1733_1734(hipcibus);
  { IF VR-mode then abort }
{  if detectvirtualrealmode then
    begin
      writeln('System is running under V-Real Mode - abort');
      halt(3);
    end; }

  { if no PCI-Bios then abort }
  if not detectPCIBios then
    begin
      writeln('PCI-BIOS not supported - abort!');
      halt(3);
    end;

  { Get PCI-Controller (PCI-Configuration) }

  (*for i:=0 to 31 do begin
  {!!! This function not work on new PC with 2024 bios !!!}
  if detectPCIdevice($1733,$13FE,i,BusNumber,FunctionNumber,
                     Interupt,BaseAddress) then
    begin
      write('N',i);
      write({' DevID:',}' #1733');
      BoardID:=port[BaseAddress+$4] and $0F;
      if BoardID=3 then
        int1733:=IRQVect(interupt);
      write(' BoardID: ', BoardID);
      {write(' VenID:','#13FE');
      write(' BusNum:',hexs(BusNumber));
      write(' FunctNum:',hexs(FunctionNumber));}
      write(' BaseAdrr: ', hexs16(BaseAddress));
      writeln(' IRQ: ', Interupt);
      Bid1733[BoardID]:=BaseAddress;
    end;
  end;

  for i:=0 to 31 do begin
  {!!! This function not work on new PC with 2024 bios !!!}
  if detectPCIdevice($1734,$13FE,i,BusNumber,FunctionNumber,
                     Interupt,BaseAddress) then
    begin
      write('N',i);
      write({' DevID:',}' #1734');
      BoardID:=port[BaseAddress+$4] and $0F;
      if BoardID=3 then
        int1734:=IRQVect(interupt);
      write(' BoardID: ', BoardID);
      {write(' VenID:','#13FE');
      write(' BusNum:',hexs(BusNumber));
      write(' FunctNum:',hexs(FunctionNumber));}
      write(' BaseAdrr: ', hexs16(BaseAddress));
      writeln(' IRQ: ', Interupt);
      Bid1734[BoardID]:=BaseAddress;
    end;
  end;
  *)

  IntCount:=0; SkipData:=0; IntFor:=0;
  TrigBuf:=true; TransferMarker:=false;
  {port[Bid1734[3]+$0]:=$0; port[Bid1734[3]+$1]:=$0;
   port[Bid1734[3]+$2]:=$0; port[Bid1734[3]+$3]:=$0;}

  for i:=1 to High(Buf0) do begin
    Buf0[i][1]:=0; Buf0[i][2]:=0; Buf0[i][3]:=0; Buf0[i][4]:=0;
    Buf1[i][1]:=0; Buf1[i][2]:=0; Buf1[i][3]:=0; Buf1[i][4]:=0;
    Buf2[i][1]:=0; Buf2[i][2]:=0; Buf2[i][3]:=0; Buf2[i][4]:=0;
    Buf3[i][1]:=0; Buf3[i][2]:=0; Buf3[i][3]:=0; Buf3[i][4]:=0;
  end;
  for i:=1 to High(ZBuf0) do begin
    ZBuf0[i][1]:=0; ZBuf0[i][2]:=0; ZBuf0[i][3]:=0; ZBuf0[i][4]:=0;
    ZBuf1[i][1]:=0; ZBuf1[i][2]:=0; ZBuf1[i][3]:=0; ZBuf1[i][4]:=0;
    ZBuf2[i][1]:=0; ZBuf2[i][2]:=0; ZBuf2[i][3]:=0; ZBuf2[i][4]:=0;
    ZBuf3[i][1]:=0; ZBuf3[i][2]:=0; ZBuf3[i][3]:=0; ZBuf3[i][4]:=0;
  end;

  GetIntVec(Int1733,@OldData1733);
  port[Bid1733[3]+$8]:=$1;
    port[Bid1733[0]+$8]:=$0;
    port[Bid1733[1]+$8]:=$0;
    port[Bid1733[2]+$8]:=$0;
    port[Bid1733[4]+$8]:=$0;
  port[Bid1733[3]+$C]:=$0;
  port[Bid1733[3]+$10]:=$1;
  SetIntVec(Int1733,Addr(GetData1733));
  {Port[$A1]:=Port[$A1] and (not $04);}
  {Port[$A1]:=Port[$A1] or ($04);}
  RecordMarker:=1;
  r:=Readkey;
  if r=#27 then Exit;

  SetLogFile;

  writeln('');
  {randomize;}
  repeat
    {port[Bid1734[3]+$1]:={RecordMarker;{Random(255);}
    {for i:=0 to 60 do delay(1000);}
    {Port[$A1]:=Port[$A1] and (not $04);}
    {port[Bid1734[3]+$0]:=$1;
    delay(100);
    port[Bid1734[3]+$0]:=$0;
    writeln((port[Bid1733[3]+$0])+
            (port[Bid1733[3]+$1])+
            (port[Bid1733[3]+$2])+
            (port[Bid1733[3]+$3]));}

    if RecordMarker=257 then
      writeln('-------------------------------------')
    else begin
      if TrigBuf then
        description:=hexs8(Buf0[RecordMarker-1][1])+hexs8(Buf0[RecordMarker-1][2])+
                     hexs8(Buf0[RecordMarker-1][3])+hexs8(Buf0[RecordMarker-1][4])+':'+
                     hexs8(Buf1[RecordMarker-1][1])+hexs8(Buf1[RecordMarker-1][2])+
                     hexs8(Buf1[RecordMarker-1][3])+hexs8(Buf1[RecordMarker-1][4])+':'+
                     hexs8(Buf2[RecordMarker-1][1])+hexs8(Buf2[RecordMarker-1][2])+
                     hexs8(Buf2[RecordMarker-1][3])+hexs8(Buf2[RecordMarker-1][4])+' '+
                     hexs8(Buf3[RecordMarker-1][1])+' '+hexs8(Buf3[RecordMarker-1][2])+' '+
                     hexs8(Buf3[RecordMarker-1][3])+' '+hexs8(Buf3[RecordMarker-1][4])
      else
        description:=hexs8(ZBuf0[RecordMarker-1][1])+hexs8(ZBuf0[RecordMarker-1][2])+
                     hexs8(ZBuf0[RecordMarker-1][3])+hexs8(ZBuf0[RecordMarker-1][4])+':'+
                     hexs8(ZBuf1[RecordMarker-1][1])+hexs8(ZBuf1[RecordMarker-1][2])+
                     hexs8(ZBuf1[RecordMarker-1][3])+hexs8(ZBuf1[RecordMarker-1][4])+':'+
                     hexs8(ZBuf2[RecordMarker-1][1])+hexs8(ZBuf2[RecordMarker-1][2])+
                     hexs8(ZBuf2[RecordMarker-1][3])+hexs8(ZBuf2[RecordMarker-1][4])+' '+
                     hexs8(ZBuf3[RecordMarker-1][1])+' '+hexs8(ZBuf3[RecordMarker-1][2])+' '+
                     hexs8(ZBuf3[RecordMarker-1][3])+' '+hexs8(ZBuf3[RecordMarker-1][4]);

      ShowStatusLine(description);
    end;

    if TransferMarker then begin
      if IntCount > 28256363 then begin   {Size 28256363*38=1073741794 Byte ~1Gb}
        Close(Flog);
        SetLogFile;
        IntCount:=0;
      end;
      if TrigBuf then begin
      for i:=1 to High(Buf0) do begin
        description:=hexs8(Buf0[i][1])+hexs8(Buf0[i][2])+
                     hexs8(Buf0[i][3])+hexs8(Buf0[i][4])+':'+
                     hexs8(Buf1[i][1])+hexs8(Buf1[i][2])+
                     hexs8(Buf1[i][3])+hexs8(Buf1[i][4])+':'+
                     hexs8(Buf2[i][1])+hexs8(Buf2[i][2])+
                     hexs8(Buf2[i][3])+hexs8(Buf2[i][4])+' '+
                     hexs8(Buf3[i][1])+' '+hexs8(Buf3[i][2])+' '+
                     hexs8(Buf3[i][3])+' '+hexs8(Buf3[i][4])+' ';
        writeln(Flog, description+'   N', i:3, 'Buf1');
      end;
      end
      else begin
      for i:=1 to High(ZBuf0) do begin
        description:=hexs8(ZBuf0[i][1])+hexs8(ZBuf0[i][2])+
                     hexs8(ZBuf0[i][3])+hexs8(ZBuf0[i][4])+':'+
                     hexs8(ZBuf1[i][1])+hexs8(ZBuf1[i][2])+
                     hexs8(ZBuf1[i][3])+hexs8(ZBuf1[i][4])+':'+
                     hexs8(ZBuf2[i][1])+hexs8(ZBuf2[i][2])+
                     hexs8(ZBuf2[i][3])+hexs8(ZBuf2[i][4])+' '+
                     hexs8(ZBuf3[i][1])+' '+hexs8(ZBuf3[i][2])+' '+
                     hexs8(ZBuf3[i][3])+' '+hexs8(ZBuf3[i][4])+' ';
        writeln(Flog, description+'   N', i:3, 'Buf2');
      end;
      end;
      {writeln(Flog, '--------------------------------------');}
       writeln(Flog, IntCount,'------------------------------');
       TransferMarker:=false;
    end;

    {r:=Readkey;}
  until KeyPressed;

  if RecordMarker <> 257 then
    if TrigBuf then begin
      for i:=1 to High(Buf0) do begin
        description:=hexs8(Buf0[i][1])+hexs8(Buf0[i][2])+
                     hexs8(Buf0[i][3])+hexs8(Buf0[i][4])+':'+
                     hexs8(Buf1[i][1])+hexs8(Buf1[i][2])+
                     hexs8(Buf1[i][3])+hexs8(Buf1[i][4])+':'+
                     hexs8(Buf2[i][1])+hexs8(Buf2[i][2])+
                     hexs8(Buf2[i][3])+hexs8(Buf2[i][4])+' '+
                     hexs8(Buf3[i][1])+' '+hexs8(Buf3[i][2])+' '+
                     hexs8(Buf3[i][3])+' '+hexs8(Buf3[i][4])+' ';
        writeln(Flog, description+'   N', i:3, 'Buf1');
      end;
    end
    else begin
      for i:=1 to High(Zbuf0) do begin
        description:=hexs8(ZBuf0[i][1])+hexs8(ZBuf0[i][2])+
                     hexs8(ZBuf0[i][3])+hexs8(ZBuf0[i][4])+':'+
                     hexs8(ZBuf1[i][1])+hexs8(ZBuf1[i][2])+
                     hexs8(ZBuf1[i][3])+hexs8(ZBuf1[i][4])+':'+
                     hexs8(ZBuf2[i][1])+hexs8(ZBuf2[i][2])+
                     hexs8(ZBuf2[i][3])+hexs8(ZBuf2[i][4])+' '+
                     hexs8(ZBuf3[i][1])+' '+hexs8(ZBuf3[i][2])+' '+
                     hexs8(ZBuf3[i][3])+' '+hexs8(ZBuf3[i][4])+' ';
        writeln(Flog, description+'   N', i:3, 'Buf2');
      end;
    end;
  writeln('');
  writeln('Foreign interrupt: ', IntFor);
  writeln(Flog,'Foreign interrupt: ', IntFor);
  Close(Flog);

  port[Bid1733[3]+$8]:=$0;
  {Port[$A1]:=Port[$A1] or ($04);}
  SetIntVec(Int1733,Addr(oldData1733));
  {Port[$20]:=$20;
  if int1733 >= $70 then
    Port[$A0]:=$20;}

  writeln('press any key to END');
  r:=Readkey;
  Textbackground(black);
  clrscr;
end.
