# Python 3, standard library only. Paste QR JSON from the hub.
import json, ssl, socket, hashlib, http.client, hmac
p = json.loads(input('QR JSON: '))
def request(method, path, body=None, token=None):
    c = http.client.HTTPSConnection(p['host'], p['port'], context=ssl._create_unverified_context(), timeout=5)
    try:
        c.connect()
        if not hmac.compare_digest(hashlib.sha256(c.sock.getpeercert(binary_form=True)).hexdigest(), p['pin']):
            raise RuntimeError('Certificate fingerprint mismatch')
        headers = {'Content-Type': 'application/json'}
        if token: headers['Authorization'] = 'Bearer ' + token
        c.request(method, path, json.dumps(body) if body else None, headers)
        r = c.getresponse(); return r.status, json.loads(r.read())
    finally: c.close()
print(request('GET', '/api/v1/health'))
status, result = request('POST', '/api/v1/pair', {'code': p['code'], 'name': 'Windows Testclient'})
print('Pairing:', status)
if status == 201:
    input('Grant kuehlschrank permission on hub, then Enter: ')
    print(request('GET', '/api/v1/access/kuehlschrank', token=result['token']))
    input('Revoke device on hub, then Enter: ')
    print(request('GET', '/api/v1/access/kuehlschrank', token=result['token']))
