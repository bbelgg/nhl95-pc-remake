// The invite gate of the site: tools/web/nhl95-web.nginx. Everything there holds the original game
// files, so nothing may be served without a valid invite.
//   node tests/web/gate.mjs
// It reads the file first: which rules every place of the site has, and what its maps say for good,
// bad and missing invites. Where nginx is installed (NGINX names another program) it then runs the
// same file on this computer, without its certificates, and asks it. Needs nothing else, no build.
import { execFileSync, spawn, spawnSync } from 'node:child_process';
import { createServer } from 'node:http';
import { mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { request } from 'node:http';
import { join } from 'node:path';
import { check, finish, freePort, root, until } from './lib.mjs';

const SITE = 'nhl95.example.com';        // (tools/web/install-site.sh puts the real one there)
const source = readFileSync(join(root, 'tools/web/nhl95-web.nginx'), 'utf8').replaceAll('@SITE@', SITE);
const out = join(root, 'tmp/web/gate-test');
rmSync(out, { recursive: true, force: true });
mkdirSync(out, { recursive: true });
const GOOD = 'a'.repeat(40) + '-_9', SHARED = 'b'.repeat(43), BAD = 'c'.repeat(43);
const INVITES = `"${GOOD}" "Ann.B";\n"${SHARED}" "shared";\n`;
writeFileSync(join(out, 'invites.map'), INVITES);

// --- the file as a tree: [{ words, line, block }]
const parse = (text) => {
	const tokens = [...text.matchAll(/#[^\n]*|"((?:[^"\\]|\\.)*)"|'((?:[^'\\]|\\.)*)'|([{};])|([^\s{};"']+)|\n/g)];
	const base = [];
	const stack = [base];
	let words = [], line = 1;
	for (const t of tokens) {
		if (t[0] === '\n') line++;
		else if (t[0][0] === '#') continue;
		else if (t[3] === ';' || t[3] === '{') {
			const entry = { words, line };
			stack.at(-1).push(entry);
			words = [];
			if (t[3] === '{') { entry.block = []; stack.push(entry.block); }
		} else if (t[3] === '}') {
			if (words.length || stack.length === 1) throw new Error(`line ${line}: a "}" too many, or a ";" missing before it`);
			stack.pop();
		} else {
			words.push(t[1] !== undefined ? t[1].replaceAll('\\\\', '\\') : t[2] ?? t[4]);
			line += t[0].split('\n').length - 1;
		}
	}
	if (stack.length !== 1 || words.length) throw new Error('the file ends in the middle of a block');
	return base;
};
const tree = parse(source);
const named = (block, name) => block.filter((e) => e.words[0] === name);

// --- its maps
const maps = Object.fromEntries(named(tree, 'map').map((m) => [m.words[2].slice(1), m]));
const value = (name, given) => {
	if (name in given) return given[name];
	const map = maps[name];
	if (!map) throw new Error('no value for $' + name);
	const from = filled(map.words[1], given);
	let entries = map.block.map((e) => e.words);
	if (entries.some(([w]) => w === 'include')) {
		if (!entries.some(([w, file]) => w === 'include' && file === '/etc/nginx/nhl95-invites.map')) throw new Error('an unknown include');
		entries = entries.filter(([w]) => w !== 'include').concat(parse(INVITES).map((e) => e.words));
	}
	const rest = entries.filter(([w]) => w !== 'default');
	const hit = rest.find(([w]) => w[0] !== '~' && w.toLowerCase() === from.toLowerCase()) ?? rest.find(([w]) => w[0] === '~' && new RegExp(w.slice(1)).test(from));
	return filled((hit ?? entries.find(([w]) => w === 'default') ?? ['', ''])[1], given);
};
const filled = (text, given) => text.replace(/\$(\w+)/g, (_, name) => value(name, given));
const visit = (invite, more = {}) => ({ cookie_nhl95: invite, arg_invite: '', arg_room: '', uri: '/index.html', http_upgrade: '', ...more });
check(value('nhl95_member', visit(GOOD)) === 'Ann.B' && value('nhl95_member', visit(BAD)) === '' && value('nhl95_member', visit('')) === '', 'only the cookie of an invite makes a member');
check(value('nhl95_access_cookie', visit(GOOD)).startsWith(`nhl95=${GOOD}; Path=/; Max-Age=31536000; Secure; HttpOnly`), 'a visit of the page renews the cookie of a member');
check([visit(BAD), visit(''), visit(GOOD, { uri: '/index.pck' })].every((v) => value('nhl95_access_cookie', v) === ''), 'no cookie for others, nor with each file');
check(value('nhl95_name_cookie', visit(GOOD)).includes('nhl95_name=Ann.B;') && value('nhl95_name_cookie', visit(SHARED)).includes('Max-Age=0') && value('nhl95_name_cookie', visit(BAD)) === '', 'the name of the invite, none for the shared one');
check(value('nhl95_room_query', visit('', { arg_room: 'ab-12' })) === '?room=ab-12' && value('nhl95_room_query', visit('', { arg_room: 'a"b\r\nX: y' })) === '', 'only a room id goes through /join');

// --- its places
const servers = named(tree, 'server').map((s) => s.block);
const site = servers.find((s) => named(s, 'listen').some((l) => l.words.includes('ssl')));
const plain = servers.filter((s) => s !== site);
check(servers.length === 2 && plain.every((s) => named(s, 'location').every((l) => ['/.well-known/acme-challenge/', '/'].includes(l.words.at(-1)))
	&& named(named(s, 'location').find((l) => l.words.at(-1) === '/').block, 'return')[0].words[1] === '301' && !named(s, 'root').length), 'without encryption only the certificate check and the way to the site');
const refuses = (block, variable) => {
	// the first thing in it that decides: nothing is served or passed on before it
	const i = block.findIndex((e) => e.words[0] === 'if' && e.words.join('') === `if(${variable}=)`);
	const serve = block.findIndex((e) => ['try_files', 'proxy_pass', 'root', 'alias', 'index', 'rewrite', 'error_page', 'autoindex'].includes(e.words[0]));
	return i >= 0 && (serve < 0 || i < serve) && named(block[i].block, 'return')[0]?.words[1] === '403';
};
const places = named(site, 'location');
for (const l of places) {
	const name = l.words.slice(1).join(' ');
	check(refuses(l.block, name === '= /join' ? '$nhl95_invite' : '$nhl95_member'), `location ${name}: refused without an invite`);
	check(!named(l.block, 'location').length, `location ${name}: no place inside it with rules of its own`);
}
check(places.some((l) => l.words.join(' ') === 'location /'), 'every other address falls under location /');
check(['rewrite', 'error_page', 'return'].every((w) => !named(site, w).length) && named(site, 'autoindex')[0]?.words[1] === 'off', 'nothing for the whole site goes round them');
const inherits = places.filter((l) => l.words.at(-1) !== '/join' && named(l.block, 'add_header').length);
check(inherits.length === 0, 'no place drops the headers of the site by adding its own', inherits.map((l) => l.words.at(-1)).join(' '));
check(/private/.test(named(site, 'add_header').find((h) => h.words[1] === 'Cache-Control')?.words[2]), 'no shared cache may keep the files');

// --- and nginx itself
const nginx = process.env.NGINX ?? 'nginx';
if (spawnSync(nginx, ['-v']).error) {
	console.log('SKIP nginx is not installed here: the rules were only read, not run (NGINX names a program)');
	finish('GATE');
}
const [http, https, lobbyPort] = [await freePort(), await freePort(), await freePort()];
mkdirSync(join(out, 'site/hd'), { recursive: true });
for (const f of ['index.html', 'index.pck', 'version.json', 'hd/index.json']) writeFileSync(join(out, 'site', f), 'GAME FILES ' + f);
const lobby = createServer((q, r) => r.end('LOBBY')).listen(lobbyPort, '127.0.0.1');
const put = (text, from, to) => { if (!from.test(text)) throw new Error('not in the file: ' + from); return text.replace(from, to); };
let local = source;
local = put(local, /\/etc\/nginx\/nhl95-invites\.map/g, join(out, 'invites.map'));
local = put(local, /listen 80;\s*listen \[::\]:80;/, `listen 127.0.0.1:${http};`);
local = put(local, /listen 443 ssl http2;\s*listen \[::\]:443 ssl http2;/, `listen 127.0.0.1:${https};`);
local = put(local, /^\s*(ssl_\w+|brotli_static) .*$/gm, '');
local = put(local, /root \/opt\/nhl95-web\/current;/, `root ${join(out, 'site')};`);
local = put(local, /127\.0\.0\.1:8768/, `127.0.0.1:${lobbyPort}`);
writeFileSync(join(out, 'nginx.conf'), `daemon off; master_process off; pid ${join(out, 'pid')}; error_log ${join(out, 'error.log')};\nevents {}\nhttp {\n`
	+ ['client_body', 'proxy', 'fastcgi', 'uwsgi', 'scgi'].map((t) => `${t}_temp_path ${join(out, t)};\n`).join('') + local + '\n}\n');
const args = ['-p', out, '-c', join(out, 'nginx.conf'), '-e', join(out, 'error.log')];
execFileSync(nginx, [...args, '-t'], { stdio: 'inherit' });
const program = spawn(nginx, args, { stdio: 'inherit' });
const ask = (path, { cookie, method = 'GET', port = https } = {}) => new Promise((done, no) => {
	request({ host: '127.0.0.1', port, path, method, headers: { Host: SITE, ...(cookie ? { Cookie: cookie } : {}) } }, (r) => {
		let body = '';
		r.on('data', (d) => { body += d; }).on('end', () => done({ status: r.statusCode, body, cookies: r.headers['set-cookie'] ?? [], where: r.headers.location, headers: r.headers }));
	}).on('error', no).end();
});
try {
	await until(() => ask('/').catch(() => null), 10, 'nginx');
	const files = ['/', '/index.html', '/index.pck', '/version.json', '/hd/index.json', '/hd/', '/hd/../index.pck', '//index.pck', '/%69ndex.pck', '/ws', '/relay?t=1', '/nothing', '/hd'];
	for (const cookie of [undefined, 'nhl95=', `nhl95=${BAD}`, `nhl95=${GOOD.slice(0, -1)}`, `other=${GOOD}`, 'nhl95_name=Ann.B']) {
		const got = await Promise.all(files.map((f) => ask(f, { cookie })));
		check(got.every((r) => r.status === 403 && !/GAME FILES|LOBBY/.test(r.body) && r.cookies.length === 0), `everything is refused with ${cookie ?? 'no cookie'}`, got.map((r) => r.status).join(' '));
	}
	const cookie = 'nhl95=' + GOOD;
	const page = await ask('/', { cookie });
	check(page.status === 200 && page.body.includes('index.html') && page.cookies.some((c) => c.startsWith(`${cookie}; `) && /Max-Age=31536000/.test(c)) && page.cookies.some((c) => c.startsWith('nhl95_name=Ann.B')), 'a member gets the page, and the cookie for another year', page.cookies.join(' | '));
	const pck = await ask('/index.pck', { cookie });
	check(pck.status === 200 && !pck.cookies.some((c) => c.startsWith('nhl95=')) && /private/.test(pck.headers['cache-control']), 'and the files');
	check((await ask('/hd/index.json', { cookie })).status === 200 && (await ask('/ws', { cookie })).body === 'LOBBY', 'and the HD graphics and the lobby');
	check((await ask('/index.pck', { cookie, method: 'POST' })).status === 403, 'only to read');
	const join1 = await ask(`/join?invite=${GOOD}&room=ab-12`);
	check(join1.status === 302 && join1.where.endsWith('/?room=ab-12') && join1.cookies.some((c) => c.startsWith(cookie + ';')), 'an invite link lets in, and leads on to its room', join1.where);
	const join2 = await ask(`/join?invite=${BAD}`, { cookie });
	check(join2.status === 403 && join2.cookies.length === 0, 'an old link lets nobody in and leaves a good cookie alone');
	check((await ask('/index.pck', { port: http })).status === 301, 'without encryption: the way to the site');
} catch (err) {
	check(false, 'the test ran to its end', err.stack);
} finally {
	program.kill();
	lobby.close();
	lobby.closeAllConnections();
}
finish('GATE');
