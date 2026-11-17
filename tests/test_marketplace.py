import concurrent.futures
import hashlib
import hmac
import io
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import wave

TEMP = tempfile.TemporaryDirectory()
os.environ['DATA_DIR'] = TEMP.name
os.environ['DEMO_PAYMENTS'] = 'true'
os.environ['PAYOUT_HOLD_DAYS'] = '0'
from fastapi.testclient import TestClient
from server import app as module


def wav_bytes():
    b=io.BytesIO()
    with wave.open(b,'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(16000)
        w.writeframes(b'\0\0' * (16000*6))
    return b.getvalue()

class MarketplaceTests(unittest.TestCase):
    def setUp(self):
        for p in Path(TEMP.name).glob('grinobeats.sqlite3*'): p.unlink(missing_ok=True)
        module.limits.clear()
        def fake_process(beat_id, master_path):
            preview=module.DATA/'previews'/(beat_id+'.mp3')
            preview.write_bytes(b'test tagged preview')
            with module.db(write=True) as c:
                c.execute("UPDATE beats SET preview=?,status='draft',error='' WHERE id=?",(str(preview),beat_id))
        self.audio_patch=patch.object(module,'process_audio',side_effect=fake_process)
        self.audio_patch.start()
        self.client=TestClient(module.app)
        self.client.__enter__()
        self.producer=self.register('producer@example.com',True)
        self.buyer=self.register('buyer@example.com')
        self.other=self.register('other@example.com')
        with module.db(write=True) as c: c.execute('UPDATE users SET approved=1 WHERE id=?',(self.producer['user']['id'],))

    def tearDown(self):
        self.client.__exit__(None,None,None)
        self.audio_patch.stop()

    def register(self,email,producer=False):
        r=self.client.post('/api/auth/register',json={'email':email,'password':'long-password-123','name':email.split('@')[0],'producer':producer,'accept_terms':True})
        self.assertEqual(r.status_code,201,r.text); return r.json()

    def headers(self,account): return {'Authorization':'Bearer '+account['token']}
    def post(self,path,body=None,account=None): return self.client.post(path,json=body,headers=self.headers(account or self.producer))

    def listing(self,publish=True):
        r=self.post('/api/producer/beats',{'title':'Accra Nights','description':'Original test beat','genre':'Afrobeats','bpm':104,'musical_key':'A minor','price':65000,'rights':True,'disclosures':'None'})
        self.assertEqual(r.status_code,201,r.text)
        beat_id=r.json()['id']
        r=self.client.post('/api/producer/beats/'+beat_id+'/asset',data={'kind':'master'},files={'file':('test.wav',wav_bytes(),'audio/wav')},headers=self.headers(self.producer))
        self.assertEqual(r.status_code,200,r.text)
        beats=self.client.get('/api/producer/beats',headers=self.headers(self.producer)).json()
        self.assertTrue(beats[0]['has_preview'],beats)
        r=self.post('/api/producer/beats/'+beat_id+'/submit')
        self.assertEqual(r.status_code,200,r.text)
        if publish:
            with module.db(write=True) as c: c.execute("UPDATE beats SET status='published' WHERE id=?",(beat_id,))
        return beat_id

    def checkout(self,beat_id,account=None):
        return self.post('/api/checkout',{'beat_id':beat_id,'accept_licence':True,'channel':'web'},account or self.buyer)

    def paid(self):
        beat=self.listing(); r=self.checkout(beat)
        self.assertEqual(r.status_code,200,r.text)
        order=r.json()['id']; r=self.post('/api/orders/'+order+'/demo-pay',account=self.buyer)
        self.assertEqual(r.status_code,200,r.text)
        return beat,order

    def test_full_sale_private_download_and_balanced_ledger(self):
        beat,order=self.paid()
        self.assertEqual(self.client.get('/api/beats/'+beat).status_code,404)
        self.assertEqual(self.client.get('/api/beats').json(),[])
        self.assertEqual(self.client.get('/media/'+beat+'/preview').status_code,404)
        response=self.client.get('/api/orders/'+order+'/download',headers=self.headers(self.buyer))
        self.assertEqual(response.status_code,200)
        self.assertEqual(response.content,wav_bytes())
        licence=self.client.get('/api/orders/'+order+'/licence',headers=self.headers(self.buyer)).json()['text']
        self.assertIn(order,licence); self.assertIn(hashlib.sha256(wav_bytes()).hexdigest(),licence)
        with module.db() as c:
            self.assertEqual(c.execute('SELECT SUM(amount) FROM ledger WHERE order_id=?',(order,)).fetchone()[0],0)
            self.assertEqual(c.execute('SELECT amount FROM ledger WHERE order_id=? AND account=\'producer\'',(order,)).fetchone()[0],55250)

    def test_two_buyers_cannot_buy_same_exclusive(self):
        beat=self.listing()
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            results=list(pool.map(lambda account:self.checkout(beat,account).status_code,[self.buyer,self.other]))
        self.assertEqual(sorted(results),[200,409])

    def test_duplicate_payment_does_not_duplicate_ledger(self):
        _,order=self.paid()
        self.assertEqual(self.post('/api/orders/'+order+'/demo-pay',account=self.buyer).status_code,200)
        with module.db() as c: self.assertEqual(c.execute('SELECT COUNT(*) FROM ledger WHERE order_id=?',(order,)).fetchone()[0],3)

    def test_cross_account_download_and_payment_rejected(self):
        _,order=self.paid()
        self.assertEqual(self.client.get('/api/orders/'+order+'/download',headers=self.headers(self.other)).status_code,404)
        self.assertEqual(self.post('/api/orders/'+order+'/demo-pay',account=self.other).status_code,404)
        self.assertEqual(self.client.get('/api/orders/'+order+'/download').status_code,401)

    def test_private_file_routes_not_exposed(self):
        beat=self.listing(False)
        self.assertEqual(self.client.get('/media/'+beat+'/preview').status_code,404)
        self.assertEqual(self.client.get('/media/'+beat+'/master').status_code,404)
        self.assertEqual(self.client.get('/var/masters/'+beat+'.wav').status_code,404)

    def test_ownership_and_upload_validation(self):
        beat=self.listing()
        r=self.client.post('/api/producer/beats/'+beat+'/asset',data={'kind':'master'},files={'file':('bad.wav',b'bad','audio/wav')},headers=self.headers(self.producer))
        self.assertEqual(r.status_code,422)
        with module.db(write=True) as c: c.execute('UPDATE users SET producer=1 WHERE id=?',(self.other['user']['id'],))
        r=self.post('/api/producer/beats/'+beat+'/unpublish',account=self.other)
        self.assertEqual(r.status_code,404)

    def test_self_purchase_and_mobile_channel_rejected(self):
        beat=self.listing()
        self.assertEqual(self.checkout(beat,self.producer).status_code,409)
        self.assertEqual(self.post('/api/checkout',{'beat_id':beat,'accept_licence':True,'channel':'ios'},self.buyer).status_code,409)

    def test_wrong_amount_and_currency_never_fulfilled(self):
        beat=self.listing(); order=self.checkout(beat).json()['id']
        for amount,currency in [(1,'GHS'),(65000,'NGN')]:
            with self.assertRaises(module.HTTPException): module.fulfil(order,{'id':'fake','status':'success','reference':order,'currency':currency,'amount':amount})
        with module.db() as c: self.assertEqual(c.execute('SELECT COUNT(*) FROM ledger').fetchone()[0],0)

    def test_payout_balance_reserved_and_cannot_double_withdraw(self):
        self.paid()
        body={'amount':55250,'details':'MTN Ghana; test holder; 0000000000'}
        r=self.post('/api/producer/payouts',body)
        self.assertEqual(r.status_code,200,r.text)
        self.assertEqual(self.post('/api/producer/payouts',body).status_code,409)
        d=self.client.get('/api/producer/dashboard',headers=self.headers(self.producer)).json()
        self.assertEqual(d['available'],0)

    def test_forged_webhook_is_rejected(self):
        with patch.object(module,'PAYSTACK_KEY','test-secret'):
            r=self.client.post('/api/paystack/webhook',json={'event':'charge.success','data':{}},headers={'x-paystack-signature':'forged'})
            self.assertEqual(r.status_code,401)

    def test_valid_webhook_is_verified_and_idempotent(self):
        beat=self.listing(); order=self.checkout(beat).json()['id']
        with module.db(write=True) as c: c.execute("UPDATE orders SET provider='paystack' WHERE id=?",(order,))
        event=json.dumps({'event':'charge.success','data':{'reference':order}}).encode()
        signature=hmac.new(b'test-secret',event,hashlib.sha512).hexdigest()
        verified={'id':'provider-123','status':'success','reference':order,'currency':'GHS','amount':65000,'customer':{'email':'buyer@example.com'}}
        with patch.object(module,'PAYSTACK_KEY','test-secret'),patch.object(module,'paystack',return_value=verified) as verify:
            for _ in range(2):
                r=self.client.post('/api/paystack/webhook',content=event,headers={'x-paystack-signature':signature})
                self.assertEqual(r.status_code,200,r.text)
            self.assertEqual(verify.call_count,1)
        with module.db() as c: self.assertEqual(c.execute('SELECT COUNT(*) FROM ledger').fetchone()[0],3)

    def test_sold_beat_cannot_be_edited_or_relisted(self):
        beat,_=self.paid()
        self.assertEqual(self.post('/api/producer/beats/'+beat+'/unpublish').status_code,409)
        self.assertEqual(self.checkout(beat,self.other).status_code,409)

    def test_admin_moderation_requires_approved_producer(self):
        beat=self.listing(False)
        self.assertEqual(self.post('/api/admin/beats/'+beat,{'action':'publish'},self.buyer).status_code,403)
        with module.db(write=True) as c:
            c.execute('UPDATE users SET admin=1 WHERE id=?',(self.other['user']['id'],))
            c.execute('UPDATE users SET approved=0 WHERE id=?',(self.producer['user']['id'],))
        self.assertEqual(self.post('/api/admin/beats/'+beat,{'action':'publish'},self.other).status_code,422)
        self.assertEqual(self.post('/api/admin/users/'+self.producer['user']['id'],{'action':'approve'},self.other).status_code,200)
        self.assertEqual(self.post('/api/admin/beats/'+beat,{'action':'publish'},self.other).status_code,200)

    def test_session_revocation(self):
        self.assertEqual(self.post('/api/auth/logout',account=self.buyer).status_code,200)
        self.assertEqual(self.client.get('/api/me',headers=self.headers(self.buyer)).status_code,401)

    def test_favourite_toggle(self):
        beat=self.listing()
        self.assertTrue(self.post('/api/favourites/'+beat,account=self.buyer).json()['saved'])
        self.assertEqual(len(self.client.get('/api/favourites',headers=self.headers(self.buyer)).json()),1)
        self.assertFalse(self.post('/api/favourites/'+beat,account=self.buyer).json()['saved'])

    def test_registration_keeps_optional_producer_location_private_until_shared(self):
        account=self.client.post('/api/auth/register',json={
            'email':'location@example.com','password':'long-password-123','name':'Location Producer',
            'producer':True,'location':'Accra, Ghana','share_location':False,'accept_terms':True,
        })
        self.assertEqual(account.status_code,201,account.text)
        self.assertEqual(account.json()['user']['location'],'')

    def test_profile_image_upload_is_validated_and_returned_on_me(self):
        # A non-image must not be stored as a profile image.
        response=self.client.post('/api/me/profile-image',files={'file':('profile.jpg',b'not-an-image','image/jpeg')},headers=self.headers(self.producer))
        self.assertEqual(response.status_code,422)
        self.assertEqual(self.client.get('/api/me',headers=self.headers(self.producer)).json()['profile_image_url'],'')

    def test_account_deletion_revokes_session_and_login(self):
        self.assertEqual(self.post('/api/me/delete',{'action':'delete'},self.buyer).status_code,200)
        self.assertEqual(self.client.get('/api/me',headers=self.headers(self.buyer)).status_code,401)
        self.assertEqual(self.client.post('/api/auth/login',json={'email':'buyer@example.com','password':'long-password-123'}).status_code,401)

    def test_licence_pdf_is_private_and_valid(self):
        _,order=self.paid()
        r=self.client.get('/api/orders/'+order+'/licence.pdf',headers=self.headers(self.buyer))
        self.assertEqual(r.status_code,200)
        self.assertTrue(r.content.startswith(b'%PDF-'))
        self.assertEqual(self.client.get('/api/orders/'+order+'/licence.pdf',headers=self.headers(self.other)).status_code,404)

    def test_producer_and_admin_review_preview_authorisation(self):
        beat=self.listing(False)
        self.assertEqual(self.client.get('/api/producer/beats/'+beat+'/preview',headers=self.headers(self.producer)).status_code,200)
        self.assertEqual(self.client.get('/api/producer/beats/'+beat+'/preview',headers=self.headers(self.buyer)).status_code,403)
        self.assertEqual(self.client.get('/api/admin/beats/'+beat+'/preview',headers=self.headers(self.buyer)).status_code,403)

    def test_reviewed_order_disables_delivery_and_payout(self):
        _,order=self.paid()
        with module.db(write=True) as c:
            c.execute('UPDATE users SET admin=1 WHERE id=?',(self.other['user']['id'],))
        r=self.post('/api/admin/orders/'+order,{'action':'refund_review','reason':'Buyer dispute opened'},self.other)
        self.assertEqual(r.status_code,200,r.text)
        self.assertEqual(self.client.get('/api/orders/'+order+'/download',headers=self.headers(self.buyer)).status_code,404)
        d=self.client.get('/api/producer/dashboard',headers=self.headers(self.producer)).json()
        self.assertEqual(d['available'],0)

    def test_expired_session_is_rejected(self):
        with module.db(write=True) as c: c.execute('UPDATE sessions SET expires=0 WHERE user_id=?',(self.buyer['user']['id'],))
        self.assertEqual(self.client.get('/api/me',headers=self.headers(self.buyer)).status_code,401)

if __name__=='__main__': unittest.main(verbosity=2)
