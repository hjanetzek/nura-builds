import struct, time, select, os, sys
# EV_SW: 2 headphone, 4 microphone, 6 lineout, 7 jack physical; EV_KEY: media/volume buttons on the headset
sw={2:"HEADPHONE_INSERT",4:"MICROPHONE_INSERT",6:"LINEOUT_INSERT",7:"JACK_PHYSICAL_INSERT"}
key={226:"MEDIA",164:"PLAYPAUSE",115:"VOLUMEUP",114:"VOLUMEDOWN",582:"VOICECOMMAND"}
fd=os.open(sys.argv[1], os.O_RDONLY); end=time.time()+float(sys.argv[2])
print("reading", flush=True)
while time.time()<end:
    r,_,_=select.select([fd],[],[],1)
    if not r: continue
    d=os.read(fd, 16*64)
    for i in range(0,len(d),16):
        sec,usec,t,c,v=struct.unpack("llHHi", d[i:i+16])
        if t==5: print(f"SW {sw.get(c,c)} = {v}", flush=True)
        elif t==1: print(f"KEY {key.get(c,c)} {'down' if v else 'up'}", flush=True)
