"""Operator commands. Run from project root: python -m server.manage ..."""
import argparse
import getpass
import math
import os
from pathlib import Path
import secrets
import struct
import wave
from . import app as service


def create_account(email,name,password,producer=False,admin=False):
    with service.db(write=True) as c:
        user_id=service.uid()
        c.execute('INSERT INTO users(id,email,password,name,producer,approved,admin,created) VALUES(?,?,?,?,?,?,?,?)',(user_id,email.lower(),service.password_hash(password),name,int(producer),int(producer),int(admin),service.now()))
        service.audit(c,user_id,'operator_account_created',user_id,'admin' if admin else 'demo')
    return user_id


def synth(path,bpm):
    rate=16000
    with wave.open(str(path),'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(rate)
        samples=bytearray()
        for n in range(rate*12):
            t=n/rate; beat=t*bpm/60; phase=beat%1
            kick=math.sin(2*math.pi*(45*t+5*(1-math.exp(-phase*20))))*math.exp(-phase*13)
            bass=math.sin(2*math.pi*110*t)*.18
            hat=math.sin(2*math.pi*4200*t)*math.exp(-(beat*2%1)*35)*.12
            samples.extend(struct.pack('<h',int(max(-1,min(1,kick*.45+bass+hat))*22000)))
        w.writeframes(samples)


def seed():
    if not service.DEMO: raise SystemExit('Set DEMO_PAYMENTS=true in development to seed demonstration content.')
    with service.db() as c:
        if c.execute('SELECT 1 FROM users LIMIT 1').fetchone(): raise SystemExit('Demo seeding requires an empty database. Use a separate DATA_DIR.')
    password=secrets.token_urlsafe(18)
    producer=create_account('producer@demo.invalid','JungleYaad Demo',password,True)
    create_account('buyer@demo.invalid','Demo Artist',password)
    create_account('admin@demo.invalid','Demo Admin',password,False,True)
    for title,genre,bpm,key,price in [('Accra Nights','Afrobeats',104,'A minor',65000),('Jungle Riddim','Dancehall',98,'D minor',50000),('Golden Coast','Highlife',112,'C major',70000),('After Hours','Amapiano',120,'F minor',65000)]:
        beat_id=service.uid(); master=service.DATA/'masters'/(beat_id+'.wav');synth(master,bpm)
        checksum=service.hashlib.sha256(master.read_bytes()).hexdigest()
        with service.db(write=True) as c:
            c.execute('INSERT INTO beats(id,owner,title,description,genre,bpm,musical_key,price,rights,disclosures,master,checksum,status,created) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)',(beat_id,producer,title,'DEMO: synthetic test audio, not a commercial production.',genre,bpm,key,price,1,'Synthetic demo audio only.',str(master),checksum,'processing',service.now()))
        service.process_audio(beat_id,master)
        with service.db(write=True) as c:
            row=c.execute('SELECT preview FROM beats WHERE id=?',(beat_id,)).fetchone()
            if not row['preview']: raise SystemExit('Preview failed. Install FFmpeg with flite support.')
            c.execute("UPDATE beats SET status='published' WHERE id=?",(beat_id,))
    credentials='DEVELOPMENT DEMO ONLY\nProducer: producer@demo.invalid\nBuyer: buyer@demo.invalid\nAdmin: admin@demo.invalid\nPassword (all three): '+password+'\n'
    file=service.DATA/'demo-accounts.txt';file.write_text(credentials);file.chmod(0o600)
    print(credentials)
    print('Demo credentials also saved in',file)


def main():
    p=argparse.ArgumentParser();sub=p.add_subparsers(dest='command',required=True)
    a=sub.add_parser('create-admin');a.add_argument('--email',required=True);a.add_argument('--name',default='Administrator')
    sub.add_parser('seed-demo')
    args=p.parse_args();service.init()
    if args.command=='seed-demo': seed()
    else:
        password=getpass.getpass('Admin password (10+ characters): ')
        if len(password)<10: raise SystemExit('Password too short.')
        if password!=getpass.getpass('Confirm password: '): raise SystemExit('Passwords did not match.')
        create_account(args.email,args.name,password,admin=True)
        print('Administrator created. Sign in at the web storefront and open Admin.')
if __name__=='__main__': main()
