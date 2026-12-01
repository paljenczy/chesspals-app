# Browser regression for the offline PRODUCTION-widget review harness.
# Start the harness as documented in README.md, then run:
# uv run --with playwright python tools/verify_animal_gameplay_browser.py
# Uses fixed desktop coordinates for chessground (which is canvas-rendered).
from playwright.sync_api import sync_playwright
from pathlib import Path
import json
import os
with sync_playwright() as p:
    browser=p.chromium.launch(executable_path=os.environ.get('CHROME_PATH', '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'),headless=True)
    page=browser.new_page(viewport={'width':1200,'height':1000},device_scale_factor=1)
    errors=[];console=[];stage=['boot']
    page.on('pageerror',lambda e:errors.append({'stage':stage[0],'message':str(e),'stack':e.stack}))
    page.on('console',lambda m:console.append(m.type+': '+m.text))
    page.add_init_script('''window.__plays=[];const play=HTMLMediaElement.prototype.play;HTMLMediaElement.prototype.play=function(){window.__plays.push(this.currentSrc||this.src);return play.call(this)};''')
    def enable_semantics():
        page.locator('flt-semantics-placeholder').evaluate_all('(els)=>els.forEach(e=>e.click())')
        page.wait_for_timeout(300)
    def promotion():
        page.mouse.click(417,366)  # b7 pawn in real chessground board
        page.mouse.click(344,294)  # a8; opens production promotion picker
        page.wait_for_timeout(150)
        page.mouse.click(344,294)  # choose queen, rather than auto-queening
        page.mouse.move(1100,900)
        page.wait_for_timeout(500)
        assert page.get_by_role('img',name='Bella the Bee, Furious',exact=True).count()==1,page.locator('body').inner_text()
    page.goto(os.environ.get('REVIEW_URL', 'http://localhost:8092') + '/#/bot/game/1?scene=promotion',wait_until='networkidle',timeout=120000)
    page.wait_for_timeout(2300);enable_semantics()
    assert not page.evaluate('window.__plays')
    promotion()
    assert not page.evaluate('window.__plays')
    page.screenshot(path='/tmp/chesspals-production-furious.png')
    print('PASS actual game board/promotion picker -> furious, silent by default')
    stage[0]='settings first open'
    page.mouse.click(850,30)  # review-only toolbar opens PRODUCTION SettingsScreen
    page.wait_for_timeout(600)
    switches=page.get_by_role('switch')
    assert switches.count()==2,page.locator('body').inner_text()
    assert not switches.nth(0).is_checked()
    switches.nth(0).click();page.wait_for_timeout(350)
    switches.nth(1).click();page.wait_for_timeout(350)
    page.screenshot(path='/tmp/chesspals-production-settings.png')
    stage[0]='back from first settings'
    page.mouse.click(28,88)  # existing settings Back button
    page.wait_for_timeout(500)
    stage[0]='second promotion scene'
    page.mouse.click(610,30) # fresh promotion fixture, same production screen
    page.wait_for_timeout(600)
    promotion()
    assert any('animal_reactions/bee_furious.wav' in s for s in page.evaluate('window.__plays')),page.evaluate('window.__plays')
    a=page.screenshot(clip={'x':16,'y':124,'width':80,'height':80})
    page.wait_for_timeout(300)
    b=page.screenshot(clip={'x':16,'y':124,'width':80,'height':80})
    assert a==b, 'Reduced-motion avatar must stay visually still'
    print('PASS production audio player and saved reduced-motion setting')
    stage[0]='reload'
    page.reload(wait_until='networkidle');page.wait_for_timeout(1800);enable_semantics()
    stage[0]='settings second open'
    page.mouse.click(850,30);page.wait_for_timeout(600)
    assert page.get_by_role('switch').nth(0).is_checked()
    assert page.get_by_role('switch').nth(1).is_checked()
    print('PASS sound/reduced-motion preferences restored after browser reload')
    stage[0]='back from second settings'
    page.mouse.click(28,88);page.wait_for_timeout(500)
    stage[0]='mobile resize'
    page.set_viewport_size({'width':390,'height':844});page.wait_for_timeout(500)
    page.screenshot(path='/tmp/chesspals-production-mobile.png')
    Path('/tmp/chesspals-production-browser-validation.json').write_text(json.dumps({'errors':errors,'console':console,'audioPlays':page.evaluate('window.__plays')},indent=2))
    print('ERRORS',json.dumps(errors));print('CONSOLE',json.dumps(console))
    assert not errors,errors
    assert not any('overflowed' in s or 'Exception' in s for s in console),console
    print('PASS mobile screenshot; no browser exceptions or overflow diagnostics')
    browser.close()
