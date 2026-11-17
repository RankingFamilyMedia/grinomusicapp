"""GrinoBeats functional v1 API. Private files are never mounted as static content."""
import asyncio
import base64
import hashlib
import hmac
import html
import io
import json
import os
from pathlib import Path
import re
import secrets
import smtplib
import sqlite3
import subprocess
import time
import wave
from collections import defaultdict, deque
from contextlib import asynccontextmanager, contextmanager
from email.message import EmailMessage
from urllib.parse import quote

import httpx
from fastapi import BackgroundTasks, Depends, FastAPI, HTTPException, Request, UploadFile, File, Form
from fastapi.responses import FileResponse, HTMLResponse, JSONResponse, Response
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, Field
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
DATA = Path(os.getenv('DATA_DIR', str(ROOT / 'var'))).resolve()
DB = DATA / 'grinobeats.sqlite3'
MODE = os.getenv('APP_ENV', 'development')
DIRECT_CHECKOUT = os.getenv('ALLOW_DIRECT_MOBILE_CHECKOUT', 'false').lower() == 'true'
DEMO = os.getenv('DEMO_PAYMENTS', 'false').lower() == 'true' and MODE != 'production'
PAYSTACK_KEY = os.getenv('PAYSTACK_SECRET_KEY', '')
BASE_URL = os.getenv('PUBLIC_URL', 'http://127.0.0.1:8000').rstrip('/')
COMMISSION = int(os.getenv('COMMISSION_BPS', '1500'))
HOLD_DAYS = int(os.getenv('PAYOUT_HOLD_DAYS', '7'))
MAX_UPLOAD = int(os.getenv('MAX_UPLOAD_MB', '100')) * 1024 * 1024
DEFAULT_BEAT_PRICE = int(float(os.getenv('DEFAULT_BEAT_PRICE_GHS', '300')) * 100)
GRINOMUSIC_URL = os.getenv('GRINOMUSIC_URL', 'https://grinomusic.org').rstrip('/')
GRINOMUSIC_PRIVACY_URL = os.getenv('GRINOMUSIC_PRIVACY_URL', GRINOMUSIC_URL + '/help/article?slug=privacy-policy')
GRINOMUSIC_DELETION_URL = os.getenv('GRINOMUSIC_DELETION_URL', GRINOMUSIC_URL + '/account/privacy')
LICENCE = '''GrinoBeats Exclusive Beat Licence — version 1 (launch template).
The producer grants the named buyer an exclusive commercial licence to create and distribute songs using this beat. The producer will cease new sales of this beat. Existing disclosed licences remain valid. Producer credit is required. Copyright and publishing are not transferred by this licence; any publishing/royalty split requires a separate signed agreement. The buyer may not resell the instrumental itself or enrol it in Content ID without written agreement. Samples and prior licences are disclosed below. This template must be reviewed and approved by the operator before real-money launch.'''


def now(): return int(time.time())
def uid(): return secrets.token_hex(16)
def fail(code, detail): raise HTTPException(code, detail)

@contextmanager
def db(write=False):
    DATA.mkdir(parents=True, exist_ok=True)
    c = sqlite3.connect(DB, timeout=30)
    c.row_factory = sqlite3.Row
    c.execute('PRAGMA foreign_keys=ON')
    try:
        if write: c.execute('BEGIN IMMEDIATE')
        yield c
        c.commit()
    except Exception:
        c.rollback()
        raise
    finally: c.close()


def init():
    DATA.mkdir(parents=True, exist_ok=True)
    for x in ['masters', 'previews', 'artworks', 'profiles', 'incoming']: (DATA / x).mkdir(exist_ok=True)
    with db() as c:
        c.execute('PRAGMA journal_mode=WAL')
        c.executescript((Path(__file__).parent / 'schema.sql').read_text())
        # Additive migrations keep existing GrinoBeats installations and data intact.
        columns = {row[1] for row in c.execute('PRAGMA table_info(users)').fetchall()}
        if 'location' not in columns:
            c.execute("ALTER TABLE users ADD COLUMN location TEXT NOT NULL DEFAULT ''")
        if 'profile_image' not in columns:
            c.execute("ALTER TABLE users ADD COLUMN profile_image TEXT NOT NULL DEFAULT ''")
    if not 0 <= COMMISSION <= 10000: raise RuntimeError('COMMISSION_BPS must be 0..10000')
    if MODE == 'production':
        if not BASE_URL.startswith('https://'): raise RuntimeError('Production requires HTTPS PUBLIC_URL')
        if os.getenv('DEMO_PAYMENTS', 'false').lower() == 'true': raise RuntimeError('Demo payments forbidden in production')
        if PAYSTACK_KEY.startswith('sk_live_') and os.getenv('LIVE_PAYMENTS_APPROVED') != 'true':
            raise RuntimeError('Set LIVE_PAYMENTS_APPROVED only after release review')
    # A stopped development process cannot strand an upload forever.
    with db(write=True) as c:
        c.execute("UPDATE beats SET status='processing_failed',error='Processing interrupted. Upload master again.' WHERE status='processing'")

@asynccontextmanager
async def lifespan(app):
    init()
    yield

app = FastAPI(title='GrinoBeats API', version='1.0.0', lifespan=lifespan)
limits = defaultdict(deque)

@app.middleware('http')
async def security(request, call_next):
    key = (request.client.host if request.client else 'local', request.url.path)
    if request.method == 'POST':
        q = limits[key]
        t = time.monotonic()
        while q and q[0] < t - 60: q.popleft()
        cap = 12 if '/auth/' in request.url.path else 90
        if len(q) >= cap: return JSONResponse({'detail': 'Too many requests; try again shortly.'}, status_code=429)
        q.append(t)
        if len(limits) > 10000:
            for k in list(limits):
                if not limits[k] or limits[k][-1] < t - 60: del limits[k]
    response = await call_next(request)
    response.headers['X-Content-Type-Options'] = 'nosniff'
    response.headers['Referrer-Policy'] = 'no-referrer'
    response.headers['X-Frame-Options'] = 'DENY'
    if request.url.path.startswith(('/api/', '/download/')): response.headers['Cache-Control'] = 'no-store'
    response.headers['Content-Security-Policy'] = "default-src 'self'; img-src 'self' data: blob:; media-src 'self' blob:; script-src 'self'; style-src 'self' 'unsafe-inline'; connect-src 'self'; object-src 'none'; frame-ancestors 'none'; base-uri 'self'"
    return response


def password_hash(password, salt=None):
    salt = salt or secrets.token_hex(16)
    return salt + ':' + hashlib.pbkdf2_hmac('sha256', password.encode(), salt.encode(), 310000).hex()


def check_password(password, hashed):
    return hmac.compare_digest(password_hash(password, hashed.split(':')[0]), hashed)


def public_user(row):
    result = {k: row[k] for k in ('id','email','name','producer','approved','admin')}
    # Location is an optional producer profile field; it is never collected silently.
    result['location'] = row['location'] if 'location' in row.keys() else ''
    has_image = 'profile_image' in row.keys() and bool(row['profile_image'])
    result['profile_image_url'] = '/profile-media/' + str(row['id']) if has_image else ''
    return result


def auth(request: Request):
    header = request.headers.get('authorization', '')
    if not header.startswith('Bearer '): fail(401, 'Please sign in.')
    digest = hashlib.sha256(header[7:].encode()).hexdigest()
    with db() as c:
        row = c.execute('SELECT u.* FROM users u JOIN sessions s ON s.user_id=u.id WHERE s.token=? AND s.expires>? AND u.disabled=0', (digest, now())).fetchone()
    if not row: fail(401, 'Session expired. Please sign in again.')
    return dict(row)


def producer(user=Depends(auth)):
    if not user['producer']: fail(403, 'Register as a producer first.')
    return user


def admin(user=Depends(auth)):
    if not user['admin']: fail(403, 'Administrator access required.')
    return user


def audit(c, actor, action, target, detail=''):
    c.execute('INSERT INTO audit VALUES(?,?,?,?,?,?)', (uid(), actor, action, target, detail, now()))

class Credentials(BaseModel):
    email: str = Field(min_length=5, max_length=254)
    password: str = Field(min_length=10, max_length=200)

class Registration(Credentials):
    name: str = Field(min_length=2, max_length=80)
    producer: bool = False
    location: str = Field(default='', max_length=160)
    share_location: bool = False
    accept_terms: bool

class BeatInput(BaseModel):
    title: str = Field(min_length=2,max_length=100)
    description: str = Field(default='',max_length=3000)
    genre: str = Field(min_length=2,max_length=40)
    bpm: int = Field(ge=30,le=300)
    musical_key: str = Field(min_length=1,max_length=20)
    price: int = Field(default=DEFAULT_BEAT_PRICE, ge=100,le=100000000)
    rights: bool
    disclosures: str = Field(default='',max_length=3000)

class Checkout(BaseModel):
    beat_id: str
    accept_licence: bool
    channel: str = 'web'

class PayoutInput(BaseModel):
    amount: int = Field(ge=100)
    details: str = Field(min_length=10,max_length=1200)

class Action(BaseModel):
    action: str
    reason: str = Field(default='',max_length=2000)

class Report(BaseModel):
    beat_id: str
    reason: str = Field(min_length=10,max_length=3000)

@app.get('/api/config')
def config():
    return {
        'brand':'GrinoBeats',
        'currency':'GHS',
        'demo':DEMO,
        'environment':MODE,
        'licence':LICENCE,
        'commission_bps':COMMISSION,
        'mobile_checkout':DIRECT_CHECKOUT,
        'web_checkout':bool(PAYSTACK_KEY) or DEMO,
        'max_upload_mb':MAX_UPLOAD//1024//1024,
        'default_beat_price':DEFAULT_BEAT_PRICE,
        'grinomusic_url':GRINOMUSIC_URL,
        'grinomusic_privacy_url':GRINOMUSIC_PRIVACY_URL,
        'grinomusic_deletion_url':GRINOMUSIC_DELETION_URL,
    }

@app.get('/api/health')
def health():
    with db() as c: c.execute('SELECT 1').fetchone()
    return {'status':'ok','version':'1.0.0'}

@app.post('/api/auth/register', status_code=201)
def register(body: Registration):
    email = body.email.strip().lower()
    if not re.fullmatch(r'[^\s@]+@[^\s@]+\.[^\s@]+', email): fail(422, 'Enter a valid email address.')
    if not body.accept_terms: fail(422, 'Accept the terms to continue.')
    user_id = uid()
    location = body.location.strip() if body.share_location else ''
    with db(write=True) as c:
        try:
            c.execute('INSERT INTO users(id,email,password,name,producer,location,created) VALUES(?,?,?,?,?,?,?)', (user_id,email,password_hash(body.password),body.name.strip(),int(body.producer),location,now()))
        except sqlite3.IntegrityError: fail(409, 'That email is already registered.')
        audit(c,user_id,'terms_accept',user_id,'terms-v1')
    return login(Credentials(email=email,password=body.password))

@app.post('/api/auth/login')
def login(body: Credentials):
    with db(write=True) as c:
        user = c.execute('SELECT * FROM users WHERE email=? AND disabled=0', (body.email.strip().lower(),)).fetchone()
        if not user or not check_password(body.password, user['password']): fail(401,'Email or password is incorrect.')
        token = secrets.token_urlsafe(48)
        c.execute('DELETE FROM sessions WHERE expires<?',(now(),))
        c.execute('INSERT INTO sessions VALUES(?,?,?)',(hashlib.sha256(token.encode()).hexdigest(),user['id'],now()+7*86400))
        return {'token':token,'user':public_user(user)}

@app.get('/api/me')
def me(user=Depends(auth)): return public_user(user)

@app.post('/api/me/profile-image')
async def profile_image(file: UploadFile = File(...), user=Depends(auth)):
    temporary = DATA / 'incoming' / uid()
    total = 0
    try:
        with temporary.open('wb') as out:
            while chunk := await file.read(1024 * 1024):
                total += len(chunk)
                if total > 8 * 1024 * 1024:
                    fail(413, 'Profile image must be 8 MB or smaller.')
                out.write(chunk)
        try:
            with Image.open(temporary) as image:
                image.verify()
            with Image.open(temporary) as image:
                if image.width < 64 or image.height < 64 or image.width * image.height > 25000000:
                    fail(422, 'Use an image between 64 pixels and 25 megapixels.')
                converted = image.convert('RGB')
                converted.thumbnail((1200, 1200))
                final = DATA / 'profiles' / (user['id'] + '.jpg')
                converted.save(temporary, format='JPEG', quality=90, optimize=True)
        except HTTPException:
            raise
        except Exception:
            fail(422, 'Upload a valid PNG or JPEG profile image.')
        with db(write=True) as c:
            temporary.replace(final)
            c.execute('UPDATE users SET profile_image=? WHERE id=?', (str(final), user['id']))
            audit(c, user['id'], 'profile_image_updated', user['id'])
        return public_user({**user, 'profile_image': str(final)})
    finally:
        temporary.unlink(missing_ok=True)
        await file.close()

@app.get('/profile-media/{user_id}')
def profile_media(user_id: str):
    with db() as c:
        row = c.execute("SELECT profile_image,producer,approved,disabled FROM users WHERE id=?", (user_id,)).fetchone()
    if not row or not row['producer'] or not row['approved'] or row['disabled'] or not row['profile_image']:
        fail(404, 'Profile image unavailable.')
    image = Path(row['profile_image'])
    if not image.is_file() or image.parent != (DATA / 'profiles'):
        fail(404, 'Profile image unavailable.')
    return FileResponse(image, media_type='image/jpeg')

@app.post('/api/auth/logout')
def logout(request: Request,user=Depends(auth)):
    with db(write=True) as c: c.execute('DELETE FROM sessions WHERE token=?',(hashlib.sha256(request.headers['authorization'][7:].encode()).hexdigest(),))
    return {'ok':True}

class ResetRequest(BaseModel):
    email: str
class ResetConfirm(BaseModel):
    token: str
    password: str = Field(min_length=10,max_length=200)

@app.post('/api/auth/reset-request')
def reset_request(body: ResetRequest):
    with db() as c: user = c.execute('SELECT * FROM users WHERE email=? AND disabled=0',(body.email.strip().lower(),)).fetchone()
    if user and os.getenv('SMTP_HOST'):
        token = secrets.token_urlsafe(40)
        with db(write=True) as c: c.execute('INSERT INTO reset_tokens VALUES(?,?,?)',(hashlib.sha256(token.encode()).hexdigest(),user['id'],now()+1800))
        message = EmailMessage()
        message['Subject'] = 'Reset your GrinoBeats password'
        message['From'] = os.getenv('SMTP_FROM','support@example.com')
        message['To'] = user['email']
        message.set_content('Open '+BASE_URL+'/#reset='+token+' within 30 minutes. Ignore this if you did not request a reset.')
        try:
            with smtplib.SMTP(os.environ['SMTP_HOST'],int(os.getenv('SMTP_PORT','587')),timeout=15) as smtp:
                smtp.starttls()
                if os.getenv('SMTP_USER'): smtp.login(os.environ['SMTP_USER'],os.environ['SMTP_PASSWORD'])
                smtp.send_message(message)
        except Exception: fail(503,'Email service unavailable. Please try again later.')
    return {'message':'If your account exists and email delivery is configured, a reset link has been sent.'}

@app.post('/api/auth/reset-confirm')
def reset_confirm(body: ResetConfirm):
    with db(write=True) as c:
        r=c.execute('SELECT * FROM reset_tokens WHERE token=? AND expires>?',(hashlib.sha256(body.token.encode()).hexdigest(),now())).fetchone()
        if not r: fail(400,'Reset link is invalid or expired.')
        c.execute('UPDATE users SET password=? WHERE id=?',(password_hash(body.password),r['user_id']))
        c.execute('DELETE FROM reset_tokens WHERE user_id=?',(r['user_id'],))
        c.execute('DELETE FROM sessions WHERE user_id=?',(r['user_id'],))
    return {'ok':True}

@app.post('/api/me/producer')
def become_producer(body: Action,user=Depends(auth)):
    if body.action!='accept_rights': fail(422,'Accept the producer ownership obligations.')
    with db(write=True) as c:
        c.execute('UPDATE users SET producer=1 WHERE id=?',(user['id'],))
        audit(c,user['id'],'producer_terms',user['id'],'v1')
    return {'ok':True}

@app.post('/api/me/delete')
def delete_account(body: Action,user=Depends(auth)):
    if body.action!='delete': fail(422,'Confirm deletion.')
    with db(write=True) as c:
        active=c.execute("SELECT 1 FROM orders WHERE (producer=? OR buyer=?) AND status IN ('pending','initializing','refund_review')",(user['id'],user['id'])).fetchone()
        if active: fail(409,'Contact support to resolve pending orders before account deletion.')
        c.execute("UPDATE users SET email=?,name='Deleted account',password=?,disabled=1 WHERE id=?",(user['id']+'@deleted.invalid',password_hash(secrets.token_urlsafe(32)),user['id']))
        c.execute('DELETE FROM sessions WHERE user_id=?',(user['id'],))
        c.execute('DELETE FROM favourites WHERE user_id=?',(user['id'],))
        c.execute("UPDATE beats SET status='archived' WHERE owner=? AND status!='sold'",(user['id'],))
        audit(c,user['id'],'account_deleted',user['id'],'Transactional records retained; payout review may be required.')
    return {'ok':True}


def beat_dict(row):
    d=dict(row)
    for x in ['master','preview','artwork']:
        d['has_'+x]=bool(d.pop(x,None))
    d.pop('checksum',None)
    return d

BASE_BEAT='SELECT b.*,u.name producer_name FROM beats b JOIN users u ON u.id=b.owner'

@app.get('/api/beats')
def beats(q: str='', genre: str='', min_bpm: int=30,max_bpm: int=300,offset: int=0,limit: int=40):
    if len(q)>100 or offset<0 or not 1<=limit<=100: fail(422,'Invalid search.')
    with db() as c:
        rows=c.execute(BASE_BEAT+" WHERE b.status='published' AND (?='' OR b.genre=?) AND b.bpm BETWEEN ? AND ? AND (b.title LIKE ? OR u.name LIKE ? OR b.genre LIKE ?) ORDER BY b.created DESC LIMIT ? OFFSET ?",(genre,genre,min_bpm,max_bpm,*(['%'+q+'%']*3),limit,offset)).fetchall()
    return [beat_dict(r) for r in rows]

@app.get('/api/beats/{beat_id}')
def beat_detail(beat_id: str):
    with db() as c: row=c.execute(BASE_BEAT+" WHERE b.id=? AND b.status='published'",(beat_id,)).fetchone()
    if not row: fail(404,'Beat unavailable.')
    return beat_dict(row)

@app.get('/api/producer/beats')
def my_beats(user=Depends(producer)):
    with db() as c: return [beat_dict(r) for r in c.execute(BASE_BEAT+' WHERE b.owner=? ORDER BY b.created DESC',(user['id'],))]

@app.post('/api/producer/beats',status_code=201)
def create_beat(body: BeatInput,user=Depends(producer)):
    if not body.rights: fail(422,'Confirm ownership and exclusive listing rights.')
    beat_id=uid()
    with db(write=True) as c:
        c.execute('INSERT INTO beats(id,owner,title,description,genre,bpm,musical_key,price,rights,disclosures,created) VALUES(?,?,?,?,?,?,?,?,?,?,?)',(beat_id,user['id'],body.title,body.description,body.genre,body.bpm,body.musical_key,body.price,1,body.disclosures,now()))
        audit(c,user['id'],'beat_created',beat_id,body.disclosures)
    return {'id':beat_id}


def editable(c,beat_id,user):
    b=c.execute('SELECT * FROM beats WHERE id=? AND owner=?',(beat_id,user['id'])).fetchone()
    if not b: fail(404,'Beat not found.')
    if b['status'] in ('sold','reserved','processing'): fail(409,'This beat is locked.')
    return b

@app.put('/api/producer/beats/{beat_id}')
def edit_beat(beat_id: str,body: BeatInput,user=Depends(producer)):
    if not body.rights: fail(422,'Confirm ownership rights.')
    with db(write=True) as c:
        editable(c,beat_id,user)
        c.execute("UPDATE beats SET title=?,description=?,genre=?,bpm=?,musical_key=?,price=?,rights=1,disclosures=?,status='draft' WHERE id=?",(body.title,body.description,body.genre,body.bpm,body.musical_key,body.price,body.disclosures,beat_id))
    return {'ok':True}


def process_audio(beat_id,master_path):
    preview=DATA/'previews'/(beat_id+'.mp3')
    try:
        # Spoken tag every 12 seconds over a low-bitrate 90-second preview.
        command=['ffmpeg','-nostdin','-y','-v','error','-i',str(master_path),'-f','lavfi','-i',"flite=text='Grino Beats preview':voice=slt",'-filter_complex','[1:a]apad=whole_dur=12,atrim=duration=12,aloop=loop=-1:size=192000,volume=0.8[tag];[0:a]volume=0.8[beat];[beat][tag]amix=inputs=2:duration=first:normalize=0[out]','-map','[out]','-t','90','-ar','44100','-ac','2','-b:a','96k',str(preview)]
        result=subprocess.run(command,capture_output=True,timeout=180)
        if result.returncode: raise RuntimeError('Audio encoding failed. Check FFmpeg flite support.')
        with db(write=True) as c: c.execute("UPDATE beats SET preview=?,status='draft',error='' WHERE id=?",(str(preview),beat_id))
    except Exception as exc:
        with db(write=True) as c: c.execute("UPDATE beats SET status='processing_failed',error=? WHERE id=?",(str(exc)[:300],beat_id))

@app.post('/api/producer/beats/{beat_id}/asset')
async def upload_asset(beat_id: str,tasks: BackgroundTasks,kind: str=Form(...),file: UploadFile=File(...),user=Depends(producer)):
    if kind not in ('master','artwork'): fail(422,'Asset must be master or artwork.')
    with db() as c: editable(c,beat_id,user)
    temporary=DATA/'incoming'/uid()
    total=0
    try:
        with temporary.open('wb') as out:
            while chunk:=await file.read(1024*1024):
                total+=len(chunk)
                if total>MAX_UPLOAD or (kind=='artwork' and total>8*1024*1024): fail(413,'File too large.')
                out.write(chunk)
        if kind=='master':
            try:
                with wave.open(str(temporary),'rb') as w:
                    duration=w.getnframes()/w.getframerate()
                    if not 5<=duration<=900 or w.getnchannels()>2 or w.getsampwidth() not in (2,3,4): raise ValueError()
            except Exception: fail(422,'Upload a PCM WAV, 5 seconds to 15 minutes, mono or stereo.')
            final=DATA/'masters'/(beat_id+'.wav')
            checksum=hashlib.sha256(temporary.read_bytes()).hexdigest()
        else:
            try:
                with Image.open(temporary) as image:
                    image.verify()
                with Image.open(temporary) as image:
                    if image.width*image.height>25000000: fail(422,'Image dimensions too large.')
                    image.convert('RGB').resize((800,800)).save(temporary,format='JPEG',quality=90)
            except HTTPException: raise
            except Exception: fail(422,'Upload a valid PNG or JPEG image.')
            final=DATA/'artworks'/(beat_id+'.jpg')
        with db(write=True) as c:
            editable(c,beat_id,user) # Recheck under write lock, not just before upload.
            temporary.replace(final)
            if kind=='master':
                c.execute("UPDATE beats SET master=?,checksum=?,preview=NULL,status='processing',error='' WHERE id=?",(str(final),checksum,beat_id))
            else: c.execute("UPDATE beats SET artwork=?,status='draft' WHERE id=?",(str(final),beat_id))
        if kind=='master': tasks.add_task(process_audio,beat_id,final)
        return {'ok':True,'processing':kind=='master'}
    finally:
        temporary.unlink(missing_ok=True)
        await file.close()

@app.post('/api/producer/beats/{beat_id}/submit')
def submit_beat(beat_id: str,user=Depends(producer)):
    with db(write=True) as c:
        b=editable(c,beat_id,user)
        if not b['master'] or not b['preview'] or not b['rights']: fail(422,'Upload a processed master and confirm rights first.')
        c.execute("UPDATE beats SET status='awaiting_review' WHERE id=?",(beat_id,))
    return {'ok':True}

@app.post('/api/producer/beats/{beat_id}/unpublish')
def unpublish(beat_id: str,user=Depends(producer)):
    with db(write=True) as c:
        editable(c,beat_id,user)
        c.execute("UPDATE beats SET status='draft' WHERE id=?",(beat_id,))
    return {'ok':True}

@app.get('/media/{beat_id}/{kind}')
def media(beat_id: str,kind: str):
    if kind not in ('preview','artwork'): fail(404,'Not found.')
    with db() as c: b=c.execute("SELECT * FROM beats WHERE id=? AND status='published'",(beat_id,)).fetchone()
    if not b or not b[kind] or not Path(b[kind]).is_file(): fail(404,'Media unavailable.')
    return FileResponse(b[kind],media_type='audio/mpeg' if kind=='preview' else 'image/jpeg')

@app.get('/api/favourites')
def favourites(user=Depends(auth)):
    with db() as c:
        return [beat_dict(r) for r in c.execute(BASE_BEAT+" JOIN favourites f ON f.beat_id=b.id WHERE f.user_id=? AND b.status='published'",(user['id'],))]

@app.post('/api/favourites/{beat_id}')
def favourite(beat_id: str,user=Depends(auth)):
    with db(write=True) as c:
        if not c.execute("SELECT 1 FROM beats WHERE id=? AND status='published'",(beat_id,)).fetchone(): fail(404,'Beat not found.')
        exists=c.execute('SELECT 1 FROM favourites WHERE user_id=? AND beat_id=?',(user['id'],beat_id)).fetchone()
        if exists: c.execute('DELETE FROM favourites WHERE user_id=? AND beat_id=?',(user['id'],beat_id))
        else: c.execute('INSERT INTO favourites VALUES(?,?)',(user['id'],beat_id))
    return {'saved':not bool(exists)}


def paystack(method,path,payload=None):
    if not PAYSTACK_KEY: fail(503,'Payment provider has not been configured.')
    try:
        r=httpx.request(method,'https://api.paystack.co'+path,headers={'Authorization':'Bearer '+PAYSTACK_KEY},json=payload,timeout=20)
        data=r.json()
        if not r.is_success or data.get('status') is not True: fail(502,'Payment provider rejected the request. Contact support with your order reference.')
        return data['data']
    except (httpx.HTTPError,ValueError): fail(503,'Payment provider unavailable; your order is retained for reconciliation.')

@app.post('/api/checkout')
def checkout(body: Checkout,user=Depends(auth)):
    if body.channel != 'web' and not (body.channel == 'direct' and DIRECT_CHECKOUT): fail(409,'Mobile checkout is not enabled for this distribution channel.')
    if not body.accept_licence: fail(422,'Accept the licence before purchasing.')
    if not PAYSTACK_KEY and not DEMO: fail(503,'Checkout is not configured yet.')
    with db(write=True) as c:
        b=c.execute('SELECT b.*,u.name producer_name,u.approved FROM beats b JOIN users u ON u.id=b.owner WHERE b.id=?',(body.beat_id,)).fetchone()
        if not b: fail(404,'Beat not found.')
        existing=c.execute("SELECT * FROM orders WHERE beat_id=? AND buyer=? AND status IN ('pending','initializing')",(b['id'],user['id'])).fetchone()
        if existing: return dict(existing)
        if b['status']!='published' or not b['approved']: fail(409,'Beat is sold or currently reserved.')
        if b['owner']==user['id']: fail(409,'You cannot purchase your own beat.')
        order_id=uid()
        licence=LICENCE+'\n\nBeat: '+b['title']+'\nProducer: '+b['producer_name']+'\nBuyer: '+user['name']+'\nDisclosures: '+(b['disclosures'] or 'None declared')+'\nOrder: '+order_id
        c.execute('INSERT INTO orders(id,buyer,beat_id,producer,amount,commission_bps,status,provider,licence,checksum,created) VALUES(?,?,?,?,?,?,?,?,?,?,?)',(order_id,user['id'],b['id'],b['owner'],b['price'],COMMISSION,'initializing','demo' if DEMO else 'paystack',licence,b['checksum'],now()))
        c.execute("UPDATE beats SET status='reserved' WHERE id=?",(b['id'],))
    if DEMO:
        with db(write=True) as c: c.execute("UPDATE orders SET status='pending' WHERE id=?",(order_id,))
        return {'id':order_id,'provider':'demo','status':'pending','amount':b['price']}
    data=paystack('POST','/transaction/initialize',{'email':user['email'],'amount':b['price'],'currency':'GHS','reference':order_id,'callback_url':BASE_URL+'/?reference='+order_id,'metadata':{'order_id':order_id,'buyer_id':user['id']}})
    url=data.get('authorization_url','')
    if not url.startswith('https://checkout.paystack.com/'): fail(502,'Unexpected checkout destination.')
    with db(write=True) as c: c.execute("UPDATE orders SET status='pending',checkout_url=? WHERE id=?",(url,order_id))
    return {'id':order_id,'checkout_url':url,'provider':'paystack','status':'pending'}


def fulfil(reference,data):
    with db(write=True) as c:
        order=c.execute('SELECT * FROM orders WHERE id=?',(reference,)).fetchone()
        if not order: fail(404,'Unknown order reference.')
        if data.get('status')!='success' or data.get('reference')!=reference or data.get('currency')!=order['currency'] or data.get('amount')!=order['amount']: fail(409,'Payment verification does not match the order.')
        if order['provider']=='paystack':
            buyer=c.execute('SELECT email FROM users WHERE id=?',(order['buyer'],)).fetchone()
            if data.get('customer',{}).get('email','').lower()!=buyer['email'].lower(): fail(409,'Payment customer mismatch.')
        if order['status']=='paid': return {'id':reference,'status':'paid'}
        if order['status'] not in ('initializing','pending'): fail(409,'Payment requires operator reconciliation.')
        b=c.execute('SELECT * FROM beats WHERE id=?',(order['beat_id'],)).fetchone()
        if b['status']!='reserved': fail(409,'Exclusive listing state requires reconciliation.')
        provider_id=str(data.get('id',''))
        if not provider_id: fail(409,'Missing provider transaction identifier.')
        fee=order['amount']*order['commission_bps']//10000
        paid_at=now()
        try:
            c.execute("UPDATE orders SET status='paid',provider_id=?,paid=?,hold_until=? WHERE id=?",(provider_id,paid_at,paid_at+HOLD_DAYS*86400,reference))
        except sqlite3.IntegrityError: fail(409,'Transaction has already been assigned to another order.')
        c.execute("UPDATE beats SET status='sold' WHERE id=?",(b['id'],))
        for account,amount,user_id in [('gross',-order['amount'],None),('platform',fee,None),('producer',order['amount']-fee,order['producer'])]:
            c.execute('INSERT INTO ledger VALUES(?,?,?,?,?,?)',(uid(),reference,user_id,account,amount,paid_at))
        audit(c,order['buyer'],'exclusive_fulfilled',reference)
    return {'id':reference,'status':'paid'}

@app.post('/api/orders/{order_id}/demo-pay')
def demo_pay(order_id: str,user=Depends(auth)):
    if not DEMO: fail(404,'Not found.')
    with db() as c: o=c.execute("SELECT * FROM orders WHERE id=? AND buyer=? AND provider='demo'",(order_id,user['id'])).fetchone()
    if not o: fail(404,'Order not found.')
    return fulfil(order_id,{'id':'demo-'+order_id,'status':'success','reference':order_id,'currency':'GHS','amount':o['amount']})

@app.post('/api/orders/{order_id}/verify')
def verify_order(order_id: str,user=Depends(auth)):
    with db() as c: o=c.execute('SELECT * FROM orders WHERE id=? AND (buyer=? OR ?=1)',(order_id,user['id'],user['admin'])).fetchone()
    if not o: fail(404,'Order not found.')
    if o['status']=='paid': return {'id':order_id,'status':'paid'}
    data=paystack('GET','/transaction/verify/'+quote(order_id,safe=''))
    if data.get('status')=='success': return fulfil(order_id,data)
    return {'id':order_id,'status':data.get('status','pending')}

@app.post('/api/paystack/webhook')
async def webhook(request: Request):
    body=await request.body()
    if len(body)>1024*1024: fail(413,'Webhook too large.')
    signature=request.headers.get('x-paystack-signature','')
    if not PAYSTACK_KEY or not hmac.compare_digest(hmac.new(PAYSTACK_KEY.encode(),body,hashlib.sha512).hexdigest(),signature): fail(401,'Invalid webhook signature.')
    try: event=json.loads(body)
    except ValueError: fail(400,'Invalid JSON.')
    event_id=hashlib.sha256(body).hexdigest()
    with db(write=True) as c:
        prior=c.execute('SELECT status FROM webhook_events WHERE id=?',(event_id,)).fetchone()
        if prior and prior['status']=='done': return {'ok':True}
        c.execute('INSERT OR IGNORE INTO webhook_events VALUES(?,?,?,?)',(event_id,json.dumps({'event':event.get('event'),'data':{'id':event.get('data',{}).get('id'),'reference':event.get('data',{}).get('reference')}}),'received',now()))
    data=event.get('data',{})
    reference=data.get('reference','')
    if event.get('event')=='charge.success':
        verified=await asyncio.to_thread(paystack,'GET','/transaction/verify/'+quote(reference,safe=''))
        fulfil(reference,verified)
    elif event.get('event') in ('refund.processed','charge.dispute.create','charge.dispute.resolve'):
        # Stop delivery and payouts while finance reconciles; never auto-relist delivered exclusives.
        with db(write=True) as c:
            transaction=data.get('transaction',{})
            if isinstance(transaction,dict): reference=transaction.get('reference',reference)
            if reference:
                c.execute("UPDATE orders SET status='refund_review' WHERE id=? AND status='paid'",(reference,))
            audit(c,None,'provider_review_required',reference,event.get('event',''))
    with db(write=True) as c: c.execute("UPDATE webhook_events SET status='done' WHERE id=?",(event_id,))
    return {'ok':True}

@app.get('/api/orders')
def orders(user=Depends(auth)):
    with db() as c:
        return [dict(r) for r in c.execute('SELECT o.*,b.title,u.name producer_name FROM orders o JOIN beats b ON b.id=o.beat_id JOIN users u ON u.id=o.producer WHERE o.buyer=? ORDER BY o.created DESC',(user['id'],))]

@app.get('/api/orders/{order_id}/licence')
def licence(order_id: str,user=Depends(auth)):
    with db() as c: o=c.execute("SELECT * FROM orders WHERE id=? AND buyer=? AND status='paid'",(order_id,user['id'])).fetchone()
    if not o: fail(404,'Paid order not found.')
    return {'text':o['licence']+'\n\nAsset SHA-256: '+o['checksum']+'\nPaid (Unix UTC): '+str(o['paid'])+'\nAmount: GHS '+format(o['amount']/100,'.2f')}

@app.get('/api/orders/{order_id}/licence.pdf')
def licence_pdf(order_id: str,user=Depends(auth)):
    from reportlab.lib import colors
    from reportlab.lib.styles import getSampleStyleSheet
    from reportlab.lib.enums import TA_LEFT
    from reportlab.pdfbase import pdfmetrics
    from reportlab.pdfbase.ttfonts import TTFont
    from reportlab.platypus import SimpleDocTemplate, Paragraph, Spacer
    content=licence(order_id,user)['text']
    buffer=io.BytesIO()
    if 'GrinoSans' not in pdfmetrics.getRegisteredFontNames():
        pdfmetrics.registerFont(TTFont('GrinoSans',str(ROOT/'assets/fonts/DejaVuSans.ttf')))
    styles=getSampleStyleSheet()
    for name in ['Title','BodyText']:
        styles[name].fontName='GrinoSans'
    styles['BodyText'].leading=17
    styles['BodyText'].fontSize=10
    document=SimpleDocTemplate(buffer,title='GrinoBeats Purchase Licence',author='GrinoBeats by GrinoMusic',leftMargin=48,rightMargin=48)
    flow=[Paragraph('GrinoBeats',styles['Title']),Paragraph('Exclusive beat purchase record',styles['BodyText']),Spacer(1,24)]
    for line in content.split('\n'):
        flow.append(Paragraph(html.escape(line) or ' ',styles['BodyText']))
        flow.append(Spacer(1,6))
    document.build(flow)
    return Response(buffer.getvalue(),media_type='application/pdf',headers={'Content-Disposition':'attachment; filename="GrinoBeats-'+order_id+'.pdf"'})

@app.get('/api/producer/beats/{beat_id}/preview')
def own_preview(beat_id: str,user=Depends(producer)):
    with db() as c: b=c.execute('SELECT preview FROM beats WHERE id=? AND owner=?',(beat_id,user['id'])).fetchone()
    if not b or not b['preview']: fail(404,'Preview unavailable.')
    return FileResponse(b['preview'],media_type='audio/mpeg')

@app.get('/api/admin/beats/{beat_id}/preview')
def review_preview(beat_id: str,user=Depends(admin)):
    with db() as c: b=c.execute('SELECT preview FROM beats WHERE id=?',(beat_id,)).fetchone()
    if not b or not b['preview']: fail(404,'Preview unavailable.')
    return FileResponse(b['preview'],media_type='audio/mpeg')

@app.get('/api/orders/{order_id}/download')
def download(order_id: str,user=Depends(auth)):
    with db() as c:
        o=c.execute("SELECT b.master,b.title,o.checksum FROM orders o JOIN beats b ON b.id=o.beat_id WHERE o.id=? AND o.buyer=? AND o.status='paid'",(order_id,user['id'])).fetchone()
    if not o or not o['master'] or not Path(o['master']).is_file(): fail(404,'Purchased master unavailable.')
    filename=re.sub(r'[^\w -]','',o['title'])[:80]+'.wav'
    return FileResponse(o['master'],media_type='audio/wav',filename=filename)


def earnings(c,user_id):
    pending=c.execute("SELECT COALESCE(SUM(l.amount),0) FROM ledger l JOIN orders o ON o.id=l.order_id WHERE l.user_id=? AND l.account='producer' AND o.status='paid' AND o.hold_until>?",(user_id,now())).fetchone()[0]
    matured=c.execute("SELECT COALESCE(SUM(l.amount),0) FROM ledger l JOIN orders o ON o.id=l.order_id WHERE l.user_id=? AND l.account='producer' AND o.status='paid' AND o.hold_until<=?",(user_id,now())).fetchone()[0]
    payouts=c.execute("SELECT COALESCE(SUM(amount),0) FROM payouts WHERE user_id=? AND status IN ('requested','paid')",(user_id,)).fetchone()[0]
    return {'pending':pending,'available':max(0,matured-payouts),'currency':'GHS'}

@app.get('/api/producer/dashboard')
def dashboard(user=Depends(producer)):
    with db() as c:
        result=earnings(c,user['id'])
        result['live_beats']=c.execute("SELECT COUNT(*) FROM beats WHERE owner=? AND status='published'",(user['id'],)).fetchone()[0]
        result['total_sales']=c.execute("SELECT COALESCE(SUM(amount),0) FROM orders WHERE producer=? AND status='paid'",(user['id'],)).fetchone()[0]
        result['sales']=[dict(r) for r in c.execute('SELECT o.id,b.title,o.amount,o.status,o.created FROM orders o JOIN beats b ON b.id=o.beat_id WHERE o.producer=? ORDER BY o.created DESC LIMIT 100',(user['id'],))]
        result['payouts']=[dict(r) for r in c.execute('SELECT * FROM payouts WHERE user_id=? ORDER BY created DESC',(user['id'],))]
    return result

@app.post('/api/producer/payouts')
def payout(body: PayoutInput,user=Depends(producer)):
    with db(write=True) as c:
        balance=earnings(c,user['id'])
        if body.amount>balance['available']: fail(409,'Insufficient settled available balance.')
        payout_id=uid()
        c.execute('INSERT INTO payouts(id,user_id,amount,details,created) VALUES(?,?,?,?,?)',(payout_id,user['id'],body.amount,body.details,now()))
        audit(c,user['id'],'payout_requested',payout_id)
    return {'id':payout_id,'status':'requested'}

@app.post('/api/reports')
def report(body: Report,user=Depends(auth)):
    with db(write=True) as c:
        if not c.execute('SELECT 1 FROM beats WHERE id=?',(body.beat_id,)).fetchone(): fail(404,'Beat not found.')
        c.execute('INSERT INTO reports VALUES(?,?,?,?,?,?)',(uid(),user['id'],body.beat_id,body.reason,'open',now()))
    return {'ok':True}

@app.get('/api/admin/overview')
def overview(user=Depends(admin)):
    with db() as c:
        return {'users':[public_user(r) for r in c.execute('SELECT * FROM users WHERE disabled=0 ORDER BY created DESC LIMIT 200')],
                'beats':[beat_dict(r) for r in c.execute(BASE_BEAT+' ORDER BY b.created DESC LIMIT 200')],
                'orders':[dict(r) for r in c.execute('SELECT * FROM orders ORDER BY created DESC LIMIT 200')],
                'payouts':[dict(r) for r in c.execute('SELECT p.*,u.name FROM payouts p JOIN users u ON u.id=p.user_id ORDER BY p.created DESC LIMIT 200')],
                'reports':[dict(r) for r in c.execute('SELECT * FROM reports ORDER BY created DESC LIMIT 200')],
                'audit':[dict(r) for r in c.execute('SELECT * FROM audit ORDER BY created DESC LIMIT 100')]}

@app.post('/api/admin/users/{user_id}')
def admin_user(user_id: str,body: Action,user=Depends(admin)):
    if body.action not in ('approve','restrict'): fail(422,'Unknown action.')
    with db(write=True) as c:
        if not c.execute('SELECT 1 FROM users WHERE id=? AND producer=1',(user_id,)).fetchone(): fail(404,'Producer not found.')
        c.execute('UPDATE users SET approved=? WHERE id=?',(int(body.action=='approve'),user_id))
        if body.action=='restrict': c.execute("UPDATE beats SET status='suspended' WHERE owner=? AND status IN ('published','awaiting_review')",(user_id,))
        audit(c,user['id'],body.action+'_producer',user_id,body.reason)
    return {'ok':True}

@app.post('/api/admin/beats/{beat_id}')
def admin_beat(beat_id: str,body: Action,user=Depends(admin)):
    if body.action not in ('publish','reject','suspend'): fail(422,'Unknown action.')
    with db(write=True) as c:
        b=c.execute('SELECT b.*,u.approved FROM beats b JOIN users u ON u.id=b.owner WHERE b.id=?',(beat_id,)).fetchone()
        if not b: fail(404,'Beat not found.')
        if b['status'] in ('sold','reserved','processing'): fail(409,'Beat is locked.')
        if body.action=='publish' and (not b['approved'] or not b['preview'] or not b['rights'] or b['status']!='awaiting_review'): fail(422,'Producer must be approved; beat needs submission, preview and ownership declaration.')
        state={'publish':'published','reject':'rejected','suspend':'suspended'}[body.action]
        c.execute('UPDATE beats SET status=?,error=? WHERE id=?',(state,body.reason,beat_id))
        audit(c,user['id'],body.action+'_beat',beat_id,body.reason)
    return {'ok':True}

@app.post('/api/admin/payouts/{payout_id}')
def admin_payout(payout_id: str,body: Action,user=Depends(admin)):
    if body.action not in ('paid','rejected') or len(body.reason)<5: fail(422,'Provide payment evidence/reference or a rejection reason.')
    with db(write=True) as c:
        p=c.execute("SELECT * FROM payouts WHERE id=? AND status='requested'",(payout_id,)).fetchone()
        if not p: fail(409,'Payout already handled or not found.')
        if body.action=='paid':
            # Freeze all payouts if any producer order is disputed/reversed.
            if c.execute("SELECT 1 FROM orders WHERE producer=? AND status IN ('refund_review','reversed')",(p['user_id'],)).fetchone(): fail(409,'Resolve disputed payments before payout.')
        c.execute('UPDATE payouts SET status=?,reference=? WHERE id=?',(body.action,body.reason,payout_id))
        audit(c,user['id'],'payout_'+body.action,payout_id,body.reason)
    return {'ok':True}

@app.post('/api/admin/orders/{order_id}')
def admin_order(order_id: str,body: Action,user=Depends(admin)):
    if len(body.reason)<5: fail(422,'Provide an audit reason.')
    with db(write=True) as c:
        o=c.execute('SELECT * FROM orders WHERE id=?',(order_id,)).fetchone()
        if not o: fail(404,'Order not found.')
        if body.action=='cancel_unpaid' and o['status'] in ('initializing','pending'):
            if o['provider']!='demo': fail(409,'For Paystack, pending reservations are retained. Reconcile with provider/support; cancellation is not automated.')
            c.execute("UPDATE orders SET status='cancelled' WHERE id=?",(order_id,))
            c.execute("UPDATE beats SET status='published' WHERE id=?",(o['beat_id'],))
        elif body.action=='refund_review' and o['status']=='paid':
            c.execute("UPDATE orders SET status='refund_review' WHERE id=?",(order_id,))
        elif body.action=='reinstate_paid' and o['status']=='refund_review':
            c.execute("UPDATE orders SET status='paid' WHERE id=?",(order_id,))
        else: fail(409,'Unsupported order transition.')
        audit(c,user['id'],body.action,order_id,body.reason)
    return {'ok':True}

@app.post('/api/admin/reports/{report_id}')
def admin_report(report_id: str,body: Action,user=Depends(admin)):
    if body.action!='resolve': fail(422,'Unknown action.')
    with db(write=True) as c:
        c.execute("UPDATE reports SET status='resolved' WHERE id=?",(report_id,))
        audit(c,user['id'],'resolve_report',report_id,body.reason)
    return {'ok':True}

@app.get('/terms',response_class=HTMLResponse)
def terms(): return '<h1>GrinoBeats terms — launch template</h1><p>Producers must own uploaded content and honour exclusive listings. Purchases use the licence shown before checkout. Disputes, refunds and withdrawals are reviewed by the operator. Replace this template with approved legal terms before production.</p><pre>'+html.escape(LICENCE)+'</pre>'

@app.get('/privacy',response_class=HTMLResponse)
def privacy(): return '<h1>GrinoBeats privacy — launch template</h1><p>The service stores account email, password hash, uploads, purchase records, reports and payout instructions. Paystack processes web payments; this server does not collect card details. Delete an account from Account settings. Transaction records may be retained for accounting and disputes. Before launch, the operator must add its legal identity, contact, retention periods, processors and applicable rights.</p>'

app.mount('/static',StaticFiles(directory=ROOT/'web'),name='static')
@app.get('/',response_class=HTMLResponse)
def index(): return (ROOT/'web'/'index.html').read_text()
