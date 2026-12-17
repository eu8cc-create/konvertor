import functools
import http.server
import pathlib
import re
import sys
import threading
import traceback

from playwright.sync_api import sync_playwright

ROOT = pathlib.Path(__file__).resolve().parents[1] / 'src'
APP_VERSION = re.search(r"const APP_VERSION = '([^']+)'", (ROOT / 'index.html').read_text(encoding='utf-8')).group(1)


class Handler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass


def start_server():
    handler = functools.partial(Handler, directory=str(ROOT))
    server = http.server.ThreadingHTTPServer(('127.0.0.1', 0), handler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return server


def main():
    server = start_server()
    base = 'http://127.0.0.1:%d/index.html' % server.server_address[1]
    try:
        with sync_playwright() as p:
            browser = p.chromium.launch(headless=True)
            context = browser.new_context(viewport={'width': 1000, 'height': 700})
            context.add_init_script("try { localStorage.setItem('auto_update', '0'); } catch (e) {}")
            page = context.new_page()
            page_errors = []
            page.on('pageerror', lambda e: page_errors.append(str(e)))
            page.goto(base, wait_until='load')
            page.wait_for_function("() => !!document.getElementById('appVersion')")

            assert page.title() == 'Конвертер валют'
            assert page.locator('#appVersion').inner_text() == APP_VERSION
            assert page.locator('#amt_rub').get_attribute('aria-label') == 'Российские рубли (RUB)'
            assert 'Стартовые курсы' in page.locator('#rateInfo').inner_text()
            assert page.locator('#quick').count() == 0
            assert page.locator('.quick').count() == 0

            zero_hint = page.evaluate("""() => {
                const inp = document.getElementById('amt_rub');
                const hint = inp.parentNode.querySelector('.zero-hint');
                const empty = {
                    hints: document.querySelectorAll('#fields .zero-hint').length,
                    shown: hint ? getComputedStyle(hint).display : 'missing',
                    padding: parseFloat(getComputedStyle(inp).paddingLeft),
                    placeholder: inp.placeholder
                };
                inp.focus();
                const focused = {
                    shown: hint ? getComputedStyle(hint).display : 'missing',
                    padding: parseFloat(getComputedStyle(inp).paddingLeft)
                };
                inp.blur();
                document.body.classList.remove('editing');
                return { empty, focused };
            }""")
            assert zero_hint['empty']['hints'] == 3
            assert zero_hint['empty']['shown'] != 'none'
            assert zero_hint['empty']['padding'] > 4
            assert zero_hint['focused']['shown'] != 'none'
            assert zero_hint['focused']['padding'] > 4

            tiles = page.evaluate("""() => Array.from(document.querySelectorAll('#fields .flag')).map((t) => ({
                flag: !!t.querySelector('svg.flag-img'),
                code: t.querySelector('.f-code').textContent,
                hidden: t.getAttribute('aria-hidden')
            }))""")
            assert tiles == [
                {'flag': True, 'code': 'RUB', 'hidden': 'true'},
                {'flag': True, 'code': 'BYN', 'hidden': 'true'},
                {'flag': True, 'code': 'USD', 'hidden': 'true'},
            ]
            assert page.locator('.app-head h1').inner_text() == 'Валюты'

            page.fill('#amt_rub', '100')
            assert float(page.locator('#amt_byn').input_value()) > 0

            filled_hint = page.evaluate("""() => {
                const inp = document.getElementById('amt_rub');
                const hint = inp.parentNode.querySelector('.zero-hint');
                return {
                    shown: getComputedStyle(hint).display,
                    padding: parseFloat(getComputedStyle(inp).paddingLeft)
                };
            }""")
            assert filled_hint['shown'] == 'none'
            assert abs(filled_hint['padding'] - 4) < 0.5

            clear_one = page.evaluate("""() => {
                const inp = document.getElementById('amt_rub');
                inp.focus(); inp.value = '12'; inp.dispatchEvent(new Event('input', { bubbles: true }));
                const row = inp.parentNode;
                const btn = row.querySelector('.clear-one');
                const before = { shown: getComputedStyle(btn).visibility, has: row.classList.contains('has-val') };
                btn.click();
                return { before, rub: inp.value, byn: document.getElementById('amt_byn').value };
            }""")
            assert clear_one['before'] == {'shown': 'visible', 'has': True}
            assert clear_one['rub'] == '' and clear_one['byn'] == ''
            page.fill('#amt_rub', '100')

            erapi_meta = page.evaluate("""async () => {
                const realFetch = window.fetch;
                window.fetch = () => Promise.resolve({ ok: true, status: 200, json: async () => ({
                    rates: { BYN: 0.0364, USD: 0.0121, EUR: 0.0109, CNY: 0.0805, PLN: 0.0493, KZT: 5.4876, NOK: 0.1184, TRY: 0.614 },
                    time_last_update_utc: 'Thu, 13 Nov 2026 00:02:31 +0000'
                }) });
                const r = await fetchErApi();
                window.fetch = realFetch;
                return { valid: validRates(r), rateAt: r.rateAt, date: r.dateStr };
            }""")
            assert erapi_meta['valid'] is True
            assert erapi_meta['rateAt'] > 0
            assert erapi_meta['date'] != ''

            page.fill('#amt_rub', '-5')
            assert page.locator('#amt_byn').input_value() == ''
            assert page.locator('#amt_rub').evaluate("el => el.matches(':invalid')")
            page.fill('#amt_rub', '100')

            race = page.evaluate("""async () => {
                ['erapi','nbrb'].forEach(src => ['rates','fetched','date','rate_at','manual','manual_at'].forEach(k => localStorage.removeItem('src_' + src + '_' + k)));
                let release;
                const gate = new Promise(res => { release = res; });
                const realFetch = window.fetch;
                let calls = 0;
                window.fetch = () => { calls++; return gate.then(() => ({ ok: true, status: 200, json: async () => ({ rates: { BYN: 0.05, USD: 0.01, EUR: 0.011, CNY: 0.008, PLN: 0.05, KZT: 5.5, NOK: 0.12, TRY: 0.61 } }) })); };
                rateSrc = 'erapi'; store.set('rate_src', 'erapi'); setSrcUI();
                const p = updateRatesFromNet();
                const pending = { calls, loading: ratesLoading, disabled: document.getElementById('updateRateBtn').disabled };
                document.querySelector('#srcSeg button[data-src="nbrb"]').click();
                const second = await updateRatesFromNet();
                release();
                const first = await p;
                window.fetch = realFetch;
                return { pending, first, second, erapi: localStorage.getItem('src_erapi_rates'), nbrb: localStorage.getItem('src_nbrb_rates') };
            }""")
            assert race['pending']['calls'] == 1
            assert race['pending']['disabled'] is True
            assert race['first'] is True and race['second'] is False
            assert race['erapi'] is not None and race['nbrb'] is None
            assert page.locator('#updateRateBtn svg').count() == 1
            assert 'Обновляю' not in page.locator('#updateRateBtn').inner_text()

            manual = page.evaluate("""() => {
                rateSrc = 'erapi'; store.set('rate_src', 'erapi'); setSrcUI(); applySourceRates();
                const mu = document.getElementById('m_usd');
                mu.value = '90'; mu.dispatchEvent(new Event('input', { bubbles: true }));
                return { info: document.getElementById('rateInfo').innerText, cls: document.getElementById('rateInfo').className, note: document.getElementById('rateText').innerText, pressed: document.querySelector('#srcSeg button[data-src="erapi"]').getAttribute('aria-pressed') };
            }""")
            assert 'Ручной курс' in manual['info']
            assert 'manual' in manual['cls']
            assert 'Курсы изменены вручную' in manual['note']
            assert manual['pressed'] == 'true'

            fresh = page.evaluate("""() => {
                store.set('src_erapi_rates', JSON.stringify({ byn: 0.0364, usd: 82.7, eur: 91.9, cny: 12.4, pln: 20.3, kzt: 0.182, nok: 8.44, try: 1.63 }));
                store.set('src_erapi_fetched', String(Date.now()));
                store.set('src_erapi_rate_at', String(Date.now() - 2 * 24 * 3600 * 1000));
                store.set('src_erapi_manual', '');
                applySourceRates();
                return { info: document.getElementById('rateInfo').innerText, cls: document.getElementById('rateInfo').className };
            }""")
            assert 'stale' in fresh['cls']
            assert 'получено' in fresh['info']

            switch_fetch = page.evaluate("""async () => {
                rateSrc = 'nbrb'; store.set('rate_src', 'nbrb'); localStorage.removeItem('src_nbrb_rates'); localStorage.removeItem('src_nbrb_fetched'); localStorage.removeItem('src_nbrb_rate_at');
                const realFetch = window.fetch; let calls = 0;
                window.fetch = () => { calls++; return Promise.resolve({ ok: true, status: 200, json: async () => ([
                    { Cur_Abbreviation: 'RUB', Cur_Scale: 100, Cur_OfficialRate: 3.64, Date: '2026-11-13T00:00:00' },
                    { Cur_Abbreviation: 'USD', Cur_Scale: 1, Cur_OfficialRate: 3.0, Date: '2026-11-13T00:00:00' },
                    { Cur_Abbreviation: 'EUR', Cur_Scale: 1, Cur_OfficialRate: 3.3, Date: '2026-11-13T00:00:00' },
                    { Cur_Abbreviation: 'CNY', Cur_Scale: 10, Cur_OfficialRate: 4.5, Date: '2026-11-13T00:00:00' },
                    { Cur_Abbreviation: 'PLN', Cur_Scale: 1, Cur_OfficialRate: 0.74, Date: '2026-11-13T00:00:00' },
                    { Cur_Abbreviation: 'KZT', Cur_Scale: 100, Cur_OfficialRate: 0.66, Date: '2026-11-13T00:00:00' },
                    { Cur_Abbreviation: 'NOK', Cur_Scale: 1, Cur_OfficialRate: 0.307, Date: '2026-11-13T00:00:00' },
                    { Cur_Abbreviation: 'TRY', Cur_Scale: 1, Cur_OfficialRate: 0.0592, Date: '2026-11-13T00:00:00' }
                ]) }); };
                applySourceRates();
                for (let i = 0; i < 100 && ratesLoading; i++) await new Promise(r => setTimeout(r, 20));
                const stored = localStorage.getItem('src_nbrb_rates');
                window.fetch = realFetch;
                return { calls, stored };
            }""")
            assert switch_fetch['calls'] >= 1
            assert switch_fetch['stored'] is not None

            auto_online = page.evaluate("""async () => {
                rateSrc = 'erapi'; store.set('rate_src', 'erapi'); store.set('auto_update', '1');
                store.set('src_erapi_fetched', String(Date.now() - 2 * 60 * 60 * 1000));
                store.set('src_erapi_manual', '');
                const realFetch = window.fetch; let calls = 0;
                window.fetch = () => { calls++; return Promise.resolve({ ok: true, status: 200, json: async () => ({ rates: { BYN: 0.05, USD: 0.01, EUR: 0.011, CNY: 0.008, PLN: 0.05, KZT: 5.5, NOK: 0.12, TRY: 0.61 } }) }); };
                window.dispatchEvent(new Event('online'));
                for (let i = 0; i < 100 && ratesLoading; i++) await new Promise(r => setTimeout(r, 20));
                window.fetch = realFetch;
                return calls;
            }""")
            assert auto_online >= 1

            auto_visible = page.evaluate("""async () => {
                rateSrc = 'erapi'; store.set('rate_src', 'erapi'); store.set('auto_update', '1');
                store.set('src_erapi_fetched', String(Date.now() - 2 * 60 * 60 * 1000));
                store.set('src_erapi_manual', '');
                const realFetch = window.fetch; let calls = 0;
                window.fetch = () => { calls++; return Promise.resolve({ ok: true, status: 200, json: async () => ({ rates: { BYN: 0.05, USD: 0.01, EUR: 0.011, CNY: 0.008, PLN: 0.05, KZT: 5.5, NOK: 0.12, TRY: 0.61 } }) }); };
                document.dispatchEvent(new Event('visibilitychange'));
                for (let i = 0; i < 100 && ratesLoading; i++) await new Promise(r => setTimeout(r, 20));
                window.fetch = realFetch;
                return calls;
            }""")
            assert auto_visible >= 1

            app_back = page.evaluate("""() => {
                document.getElementById('navBtn').click();
                const setTitle = document.getElementById('appTitle').textContent;
                const backLabel = document.getElementById('navBtn').getAttribute('aria-label');
                const handled = appBack();
                const converterVisible = document.getElementById('viewConv').style.display !== 'none';
                return {
                    handled, converterVisible, again: appBack(),
                    setTitle, backLabel,
                    title: document.getElementById('appTitle').textContent,
                    navLabel: document.getElementById('navBtn').getAttribute('aria-label')
                };
            }""")
            assert app_back == {'handled': True, 'converterVisible': True, 'again': False, 'setTitle': 'Настройки', 'backLabel': 'К конвертеру', 'title': 'Валюты', 'navLabel': 'Настройки'}

            chips = page.evaluate("""() => {
                document.querySelector('#themeChips [data-theme="dark"]').click();
                document.querySelector('#roundChips [data-dec="4"]').click();
                const themeDark = document.documentElement.getAttribute('data-theme') === 'dark';
                const themePressed = document.querySelector('#themeChips [data-theme="dark"]').getAttribute('aria-pressed');
                const roundPressed = document.querySelector('#roundChips [data-dec="4"]').getAttribute('aria-pressed');
                return { themeDark, themePressed, roundPressed, stored: store.get('round_dec') };
            }""")
            assert chips['themeDark'] is True
            assert chips['themePressed'] == 'true'
            assert chips['roundPressed'] == 'true'
            assert chips['stored'] == '4'

            hide_edit = page.evaluate("""() => {
                const box = document.getElementById('hideOnEdit');
                const input = document.getElementById('amt_rub');
                const head = document.querySelector('.app-head');
                const actions = document.querySelector('.secondary-actions');
                const convHead = document.getElementById('convHead');
                const defaultOn = document.body.classList.contains('hide-on-edit');
                const pressedDefault = box.getAttribute('aria-checked');
                input.focus();
                const hiddenByDefault = getComputedStyle(head).display === 'none'
                    && getComputedStyle(actions).display === 'none'
                    && getComputedStyle(convHead).display === 'none';
                box.click();
                const shownAfterOff = getComputedStyle(head).display !== 'none'
                    && getComputedStyle(actions).display !== 'none'
                    && getComputedStyle(convHead).display !== 'none';
                const storedOff = store.get('hide_on_edit');
                input.blur();
                document.body.classList.remove('editing');
                box.click();
                const storedOn = store.get('hide_on_edit');
                input.focus();
                const hiddenAgain = getComputedStyle(head).display === 'none'
                    && getComputedStyle(actions).display === 'none'
                    && getComputedStyle(convHead).display === 'none';
                input.blur();
                document.body.classList.remove('editing');
                return {
                    defaultOn, pressedDefault, hiddenByDefault, shownAfterOff, storedOff,
                    storedOn, hiddenAgain, pressedAfter: box.getAttribute('aria-checked')
                };
            }""")
            assert hide_edit == {
                'defaultOn': True,
                'pressedDefault': 'true',
                'hiddenByDefault': True,
                'shownAfterOff': True,
                'storedOff': '0',
                'storedOn': '1',
                'hiddenAgain': True,
                'pressedAfter': 'true'
            }

            new_currencies = page.evaluate("""() => {
                const prev = visible.slice();
                visible = ['rub', 'byn', 'usd', 'eur', 'cny', 'pln', 'kzt', 'nok', 'try'];
                saveVisible(); renderCurList(); renderMain();
                const codes = Array.from(document.querySelectorAll('#fields .f-code')).map((el) => el.textContent);
                const flags = document.querySelectorAll('#fields .flag svg.flag-img').length;
                const inp = document.getElementById('amt_rub');
                inp.value = '1000';
                inp.dispatchEvent(new Event('input', { bubbles: true }));
                const pln = document.getElementById('amt_pln').value;
                const kzt = document.getElementById('amt_kzt').value;
                const nok = document.getElementById('amt_nok').value;
                const tr = document.getElementById('amt_try').value;
                visible = prev; saveVisible(); renderCurList(); renderMain();
                return { codes, flags, pln, kzt, nok, tr };
            }""")
            assert new_currencies['codes'] == ['RUB', 'BYN', 'USD', 'EUR', 'CNY', 'PLN', 'KZT', 'NOK', 'TRY']
            assert new_currencies['flags'] == 9
            assert new_currencies['pln'] != '' and new_currencies['kzt'] != '' and new_currencies['nok'] != '' and new_currencies['tr'] != ''

            settings = page.evaluate("""() => {
                document.getElementById('navBtn').click();
                const first = document.querySelector('#curList .cur-row.on');
                const code = first.dataset.code;
                const codeFirst = first.firstElementChild === first.querySelector('.ccode');
                const codeText = first.querySelector('.ccode').textContent;
                const nameText = first.querySelector('.cname').textContent;
                const before = visible.slice();
                const drag = first.querySelector('.drag');
                drag.dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowDown', bubbles: true }));
                const afterMove = visible.slice();
                const row = document.querySelector('#curList .cur-row.on[data-code="' + code + '"]');
                const sw = row.querySelector('.switch');
                const checkedBefore = sw.getAttribute('aria-checked');
                sw.click();
                const checkedAfter = document.querySelector('#curList .cur-row[data-code="' + code + '"] .switch').getAttribute('aria-checked');
                return { before, afterMove, checkedBefore, checkedAfter, codeFirst, codeText, nameText };
            }""")
            assert settings['afterMove'] != settings['before']
            assert settings['checkedBefore'] == 'true'
            assert settings['checkedAfter'] == 'false'
            assert settings['codeFirst'] is True
            assert settings['codeText'] == settings['before'][0].upper()
            assert settings['nameText'] != ''

            limit = page.evaluate("""() => {
                const prevVisible = visible.slice();
                visible = ['rub']; saveVisible(); renderCurList();
                let alerted = false;
                const realAlert = window.alert;
                window.alert = () => { alerted = true; };
                document.querySelector('#curList .cur-row[data-code="rub"] .switch').click();
                const toast = document.getElementById('toast').textContent;
                window.alert = realAlert;
                const result = { alerted, visible: visible.slice(), toast };
                visible = prevVisible; saveVisible(); renderCurList(); renderMain();
                return result;
            }""")
            assert limit == {'alerted': False, 'visible': ['rub'], 'toast': 'Должна остаться хотя бы одна валюта'}

            update_banner = page.evaluate("""async () => {
                const realFetch = window.fetch;
                window.fetch = (u) => {
                    if (String(u).indexOf('update.json') >= 0) return Promise.resolve({ ok: true, status: 200, json: async () => ({
                        version: '99.0.0', versionCode: 99, apkUrl: 'https://example.com/update.apk',
                        sha256: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
                        notes: 'Тестовое обновление'
                    }) });
                    return realFetch(u);
                };
                checkForUpdates(true);
                for (let i = 0; i < 50 && !document.getElementById('updateBox').classList.contains('show'); i++) await new Promise(r => setTimeout(r, 20));
                const box = document.getElementById('updateBox');
                const result = {
                    shown: box.classList.contains('show'),
                    title: document.getElementById('updateTitle').textContent,
                    note: document.getElementById('updateNote').textContent
                };
                document.getElementById('updateClose').click();
                result.hidden = !document.getElementById('updateBox').classList.contains('show');
                window.fetch = realFetch;
                return result;
            }""")
            assert update_banner['shown'] is True
            assert '99.0.0' in update_banner['title']
            assert update_banner['note'] == 'Тестовое обновление'
            assert update_banner['hidden'] is True

            check_error_silent = page.evaluate("""() => {
                const toast = document.getElementById('toast');
                toast.textContent = '';
                toast.classList.remove('show');
                window.onUpdateStatus(JSON.stringify({ status: 'check_error', message: 'HTTP 404' }));
                return { text: toast.textContent, shown: toast.classList.contains('show') };
            }""")
            assert check_error_silent == {'text': '', 'shown': False}

            manifest = page.evaluate("""async () => {
                const r = await fetch('manifest.json');
                return r.json();
            }""")
            sizes = [i['sizes'] for i in manifest['icons']]
            purposes = [i.get('purpose') for i in manifest['icons']]
            assert '192x192' in sizes and '512x512' in sizes
            assert 'maskable' in purposes
            assert 'RUB' in manifest['name'] and 'CNY' in manifest['name']

            page.evaluate("""() => {
                visible = ['byn', 'usd']; saveVisible(); renderCurList(); renderMain();
            }""")
            assert 'RUB' not in page.locator('#rateText').inner_text()
            page.evaluate("""() => { visible = ['rub', 'byn', 'usd']; saveVisible(); renderCurList(); renderMain(); }""")

            page.evaluate("() => navigator.serviceWorker.ready")
            context.set_offline(True)
            page.reload(wait_until='load')
            assert page.title() == 'Конвертер валют'
            assert page.locator('#appVersion').inner_text() == APP_VERSION
            context.set_offline(False)

            assert not page_errors, page_errors
            browser.close()
    finally:
        server.shutdown()
        server.server_close()
    print('TESTS OK')


if __name__ == '__main__':
    try:
        main()
    except Exception as exc:
        traceback.print_exc()
        print('TESTS FAILED: ' + str(exc))
        sys.exit(1)
