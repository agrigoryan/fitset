"""Firefox fallback: agent-browser's core automation targets Chromium."""
import json,pathlib
from playwright.sync_api import sync_playwright
with sync_playwright() as p:
    browser=p.firefox.launch(headless=True)
    page=browser.new_page();page.goto('http://127.0.0.1:8765/tests/browser.html')
    page.wait_for_function('window.testResult && window.testResult.status !== "running"',timeout=15000)
    result=page.evaluate('window.testResult');result['automation']='Playwright 1.62.0 Firefox build'
    browser.close()
pathlib.Path('docs/evidence/firefox-worker.json').write_text(json.dumps(result,indent=2)+'\n')
print(json.dumps(result,indent=2));assert result['status']=='pass'
