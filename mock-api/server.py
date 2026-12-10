"""AndX assessment lab fixture. Not production authentication or payment software."""
import json, os, re, secrets, socket, sqlite3, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlsplit, parse_qs

DB = os.environ.get('DB_PATH', '/data/lab.sqlite')
PORT = int(os.environ.get('PORT', '8080'))
LOCK = threading.RLock()
ACCESS, REFRESH, FAULTS, FIRED = {}, {}, {}, set()
START_BALANCE = 1_000_000_000_000
USER_RE = re.compile(r'^(alice|bob|load-user-\d{5})$')

def valid_user(user):
    return isinstance(user,str) and bool(USER_RE.fullmatch(user)) and (not user.startswith('load-user-') or int(user[-5:]) < 10000)

def db():
    c=sqlite3.connect(DB,timeout=30)
    c.row_factory=sqlite3.Row
    return c

def init():
    os.makedirs(os.path.dirname(os.path.abspath(DB)), exist_ok=True)
    with db() as c:
        c.execute('PRAGMA journal_mode=WAL')
        c.executescript('''
        CREATE TABLE IF NOT EXISTS accounts(user TEXT PRIMARY KEY,balance TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS transfers(user TEXT,key TEXT,payload TEXT,id TEXT UNIQUE,sequence INTEGER,amount TEXT,recipient TEXT,status TEXT,version INTEGER,PRIMARY KEY(user,key));
        CREATE INDEX IF NOT EXISTS transfers_order ON transfers(user,sequence DESC);
        ''')

def account(c,user):
    c.execute('INSERT OR IGNORE INTO accounts VALUES (?,?)',(user,str(START_BALANCE)))
    return int(c.execute('SELECT balance FROM accounts WHERE user=?',(user,)).fetchone()[0])

def session(user):
    a='access-'+secrets.token_hex(20); r='refresh-'+secrets.token_hex(24)
    ACCESS[a]=user; REFRESH[r]=user
    return {'userId':user,'accessToken':a,'refreshToken':r,'tokenType':'Bearer'}

def row_item(row):
    return {'id':row['id'],'sequence':row['sequence'],'version':row['version'],'status':row['status'],'amountUnits':row['amount'],'recipient':row['recipient'],'chainId':31337,'asset':'TEST','idempotencyKey':row['key']}

def synthetic(user,seq):
    return {'id':f'{user}:seed:{seq:05d}','sequence':seq,'version':1,'status':'succeeded','amountUnits':'1000000','recipient':'0x'+'1'*40,'chainId':31337,'asset':'TEST','idempotencyKey':None}

class Handler(BaseHTTPRequestHandler):
    protocol_version='HTTP/1.1'
    def log_message(self,*args): pass # Deliberately never log bearer tokens or payloads.
    def send(self,status,data,extra=None):
        raw=json.dumps(data,separators=(',',':')).encode()
        self.send_response(status)
        self.send_header('Content-Type','application/json')
        self.send_header('Content-Length',str(len(raw)))
        self.send_header('Cache-Control','no-store')
        for k,v in (extra or {}).items(): self.send_header(k,str(v))
        self.end_headers()
        try:self.wfile.write(raw)
        except (BrokenPipeError,ConnectionResetError):pass
    def body(self):
        n=int(self.headers.get('Content-Length','0'))
        if n<0 or n>8192: raise ValueError('body length')
        x=json.loads(self.rfile.read(n) or b'{}')
        if not isinstance(x,dict):raise ValueError('object required')
        return x
    def who(self):
        token=self.headers.get('Authorization','').removeprefix('Bearer ')
        with LOCK:
            if token in ACCESS:return ACCESS[token]
        # Read/write load identities are synthetic and deliberately public lab fixtures.
        if token.startswith('lab-load-user-') and valid_user(token[4:]):return token[4:]
        return None
    def do_GET(self):self.handle_request('GET')
    def do_POST(self):self.handle_request('POST')
    def handle_request(self,method):
        try:self.route(method)
        except (ValueError,KeyError,TypeError,json.JSONDecodeError):self.send(400,{'code':'INVALID_INPUT'})
        except sqlite3.OperationalError:self.send(503,{'code':'DB_BUSY'})
    def route(self,method):
        url=urlsplit(self.path); path=url.path; q=parse_qs(url.query)
        if method=='GET' and path=='/health':
            with db() as c:c.execute('SELECT 1').fetchone()
            return self.send(200,{'ready':True,'lab':True})
        if method=='POST' and path=='/v1/session':
            x=self.body(); user=x.get('userId')
            if not valid_user(user):raise ValueError('user')
            with LOCK:result=session(user)
            return self.send(200,result)
        if method=='POST' and path=='/v1/session/refresh':
            x=self.body()
            with LOCK:
                user=REFRESH.pop(x.get('refreshToken',''),None)
                if not user:return self.send(401,{'code':'REFRESH_INVALID'})
                result=session(user)
            return self.send(200,result)
        if path.startswith('/__lab__/'):
            # Available only on isolated local lab networks. Never deploy this fixture publicly.
            if method=='POST' and path=='/__lab__/fault':
                x=self.body(); user=x['userId']; mode=x['mode']
                if not valid_user(user) or mode not in ['none','drop-after-commit','rate-once','delay','overlap','stale-version']:raise ValueError('fault')
                with LOCK:
                    FAULTS[user]={'mode':mode,'delayMs':min(10000,max(0,int(x.get('delayMs',2000))))}
                    FIRED.difference_update({a for a in FIRED if a[0]==user})
                return self.send(200,{'userId':user,'mode':mode})
            if method=='POST' and path=='/__lab__/expire':
                x=self.body(); user=x['userId']
                with LOCK:
                    for k in [k for k,v in ACCESS.items() if v==user]:del ACCESS[k]
                    if x.get('refreshToo',False):
                        for k in [k for k,v in REFRESH.items() if v==user]:del REFRESH[k]
                return self.send(200,{'expired':True})
            if method=='GET' and path=='/__lab__/stats':
                user=q.get('userId',[''])[0]
                if not valid_user(user):raise ValueError('user')
                with db() as c:
                    balance=account(c,user)
                    rows=c.execute('SELECT * FROM transfers WHERE user=?',(user,)).fetchall()
                return self.send(200,{'userId':user,'balanceUnits':str(balance),'transferCount':len(rows),'totalDebitedUnits':str(sum(int(r['amount']) for r in rows)),'transfers':[row_item(r) for r in rows]})
            if method=='POST' and path=='/__lab__/version':
                x=self.body(); status=x['status']
                if status not in ['pending','succeeded']:raise ValueError('status')
                with db() as c:
                    n=c.execute('UPDATE transfers SET status=?,version=version+1 WHERE user=? AND key=?',(status,x['userId'],x['idempotencyKey'])).rowcount
                return self.send(200,{'updated':n})
            return self.send(404,{'code':'NOT_FOUND'})
        user=self.who()
        if not user:return self.send(401,{'code':'ACCESS_INVALID'})
        with LOCK: fault=dict(FAULTS.get(user,{'mode':'none'}))
        if fault['mode']=='delay':time.sleep(fault['delayMs']/1000)
        if method=='GET' and path=='/v1/account':
            with db() as c:balance=account(c,user)
            return self.send(200,{'userId':user,'balanceUnits':str(balance),'asset':'TEST','decimals':6,'chainId':31337})
        if method=='GET' and path=='/v1/transfers/by-key':
            key=q.get('key',[''])[0]
            with db() as c:row=c.execute('SELECT * FROM transfers WHERE user=? AND key=?',(user,key)).fetchone()
            return self.send(200,row_item(row)) if row else self.send(404,{'code':'NOT_FOUND'})
        if method=='GET' and path=='/v1/history':
            limit=int(q.get('limit',['50'])[0]); cursor=q.get('cursor',[None])[0]
            if not 1<=limit<=100:raise ValueError('limit')
            with db() as c:
                top=c.execute('SELECT MAX(sequence) FROM transfers WHERE user=?',(user,)).fetchone()[0] or 10000
                if cursor:
                    cu,cs,cb=cursor.split('|'); snapshot=int(cs); before=int(cb)
                    if cu!=user or not 0<=before<=snapshot+1 or not 10000<=snapshot<=top:raise ValueError('cursor')
                else:snapshot=top; before=top+1
                effective=min(snapshot+1,before+(1 if cursor and fault['mode']=='overlap' else 0))
                rows=c.execute('SELECT * FROM transfers WHERE user=? AND sequence<? AND sequence<=? ORDER BY sequence DESC LIMIT ?',(user,effective,snapshot,limit)).fetchall()
                items=[row_item(r) for r in rows]
                if len(items)<limit:
                    highest=min(10000,effective-1)
                    items.extend(synthetic(user,n) for n in range(highest,max(0,highest-(limit-len(items))),-1))
            if fault['mode']=='stale-version':
                for item in items:
                    if item['idempotencyKey'] is not None:item['version']=max(1,item['version']-1); item['status']='pending'
            last=items[-1]['sequence'] if items else 0
            return self.send(200,{'userId':user,'items':items,'nextCursor':f'{user}|{snapshot}|{last}' if last>1 else None,'snapshot':snapshot})
        if method=='POST' and path=='/v1/transfers':
            x=self.body(); key=self.headers.get('Idempotency-Key','')
            if not re.fullmatch(r'[A-Za-z0-9:_-]{1,80}',key):raise ValueError('key')
            amount=x.get('amountUnits'); recipient=x.get('recipient')
            if not isinstance(amount,str) or not re.fullmatch(r'[1-9][0-9]{0,77}',amount):raise ValueError('amount')
            if not isinstance(recipient,str) or not re.fullmatch(r'0x[0-9a-fA-F]{40}',recipient) or int(recipient,16)==0:raise ValueError('recipient')
            if type(x.get('chainId')) is not int or x['chainId']!=31337 or set(x)!={'recipient','chainId','amountUnits'}:raise ValueError('payload')
            payload=json.dumps({'recipient':recipient.lower(),'chainId':31337,'amountUnits':amount},sort_keys=True)
            with LOCK:
                fk=(user,key,'rate')
                rate=fault['mode']=='rate-once' and fk not in FIRED
                if rate:FIRED.add(fk)
            if rate:return self.send(429,{'code':'RATE_LIMITED'},{'Retry-After':'1'})
            with db() as c:
                c.execute('BEGIN IMMEDIATE')
                balance=account(c,user)
                row=c.execute('SELECT * FROM transfers WHERE user=? AND key=?',(user,key)).fetchone()
                if row:
                    if row['payload']!=payload:return self.send(409,{'code':'IDEMPOTENCY_CONFLICT'})
                    result=row_item(row); status=200; created=False
                else:
                    if int(amount)>balance:return self.send(422,{'code':'INSUFFICIENT_FUNDS'})
                    seq=(c.execute('SELECT MAX(sequence) FROM transfers WHERE user=?',(user,)).fetchone()[0] or 10000)+1
                    ident=user+':'+key
                    c.execute('INSERT INTO transfers VALUES (?,?,?,?,?,?,?,?,?)',(user,key,payload,ident,seq,amount,recipient.lower(),'succeeded',1))
                    c.execute('UPDATE accounts SET balance=? WHERE user=?',(str(balance-int(amount)),user))
                    result=row_item(c.execute('SELECT * FROM transfers WHERE user=? AND key=?',(user,key)).fetchone()); status=201; created=True
            with LOCK:
                fk=(user,key,'drop')
                drop=fault['mode']=='drop-after-commit' and created and fk not in FIRED
                if drop:FIRED.add(fk)
            if drop:
                self.close_connection=True
                try:self.connection.shutdown(socket.SHUT_RDWR)
                except OSError:pass
                return self.connection.close()
            return self.send(status,result)
        return self.send(404,{'code':'NOT_FOUND'})

class LabServer(ThreadingHTTPServer):
    request_queue_size=1024
    daemon_threads=True

if __name__=='__main__':
    init()
    server=LabServer(('0.0.0.0',PORT),Handler)
    print(f'AndX local lab ready on {PORT}',flush=True)
    server.serve_forever()
