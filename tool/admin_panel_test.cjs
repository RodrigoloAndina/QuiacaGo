// node tool/admin_panel_test.cjs [path/to/playwright-core] [browser executable]
const {chromium} = require(process.argv[2] || 'playwright-core');
const {server} = require('../server');
const assert = require('node:assert/strict');

(async () => {
  const browser = await chromium.launch({executablePath:process.argv[3]});
  try {
    await new Promise(resolve => server.listen(0,'127.0.0.1',resolve));
    const page = await browser.newPage({viewport:{width:1360,height:870}});
    const errors = [];
    page.on('pageerror', error => {errors.push(error); console.error(error.message)});
    page.on('dialog', dialog => dialog.accept());
    page.setDefaultTimeout(3500);
    const docs = ['license','insurance','vtv','dni_front','dni_back'].map(document_type =>
      ({document_type,status:'pending',expires_at:'2099-01-01',storage_path:document_type}));
    const driver = {id:'11111111-1111-1111-1111-111111111111',full_name:'María López',phone:'123',plate:'AA 123 ZZ',documents:docs};
    let fares = {day_amount:3000,night_amount:3500};
    const calls = [];
    // No external traffic. Record administrative writes only in memory.
    await page.route('**/*', route => {
      const request = route.request();
      const url = new URL(request.url());
      if (url.hostname === '127.0.0.1') return route.continue();
      if (!url.hostname.endsWith('.supabase.co')) return route.abort();
      const name = url.pathname.split('/').pop();
      const body = request.postDataJSON() || {};
      calls.push([name,body]);
      if (name === 'set_fare_settings') fares = {day_amount:body.p_day_amount, night_amount:body.p_night_amount};
      if (name === 'review_driver_and_notify') {
        driver.operational = body.p_approved;
        driver.suspension_reason = body.p_approved ? null : 'Baja administrativa';
        driver.approved_until = body.p_approved ? '2098-01-01T12:00:00Z' : null;
      }
      const data = {
        token:{user:{id:'admin'},access_token:'fake'}, profiles:[{role:'admin'}],
        admin_operations_summary:{trips_today:27,drivers_total:10,drivers_eligible:6,passengers_total:251,trips_active:3,trips_cancelled_today:2,
          demand_by_hour:[2,1,0,1,3,4,3,8,5].map(count=>({count}))},
        admin_driver_directory:[driver,{suspension_reason:null,id:'22222222-2222-2222-2222-222222222222',full_name:'Carlos Ruiz',documents:[{...docs[0],expires_at:'2000-01-01'}]}],
        admin_list_payment_disputes:[{id:'test',trip_id:'trip',status:'open',passenger_name:'Juan'}],
        fare_settings:[fares],driver_documents:url.search.includes('22222222') ? [{...docs[0],expires_at:'2000-01-01'},...docs.slice(1)] : docs
      };
      return route.fulfill({json:url.pathname.includes('/sign/') ? {signedURL:'/fake'} : data[name] || []});
    });
    await page.goto('http://127.0.0.1:'+server.address().port+'/admin/');
    await page.fill('#adminEmail','panel@example.org');
    await page.fill('#adminPassword','test');
    await page.click('#adminLoginButton');
    await page.waitForSelector('#operationsStatus:text("Actualizado")');
    assert.equal(await page.locator('.val-label').nth(7).innerText(),'8');
    await page.click('[data-count=pending]');
    const row = page.locator('#driversTableBody tr');
    await page.waitForSelector('#driversTableBody button');
    assert.equal(await row.count(),1);
    await page.fill('#driverSearchInput','maria');
    await row.locator('button').click();
    await page.click('#approveDriver');
    await page.waitForSelector('#driverFeedback:text("confirmada")');
    await page.selectOption('#driverFilter','active');
    await row.locator('button').click();
    await page.click('#docsModal .btn-red');
    await page.waitForSelector('#driverFeedback:text("Baja")');
    assert.deepEqual(calls.filter(([n])=>n==='review_driver_and_notify').map(([,b])=>b.p_approved),[true,false]);
    await page.selectOption('#driverFilter','expired');
    await page.fill('#driverSearchInput','');
    await row.locator('button').click();
    await page.waitForSelector('#approveDriver');
    assert.equal(await page.isDisabled('#approveDriver'),true);
    await page.keyboard.press('Escape');
    const nav = page.locator('.nav-item');
    await nav.nth(2).click();
    await page.click('#paymentDisputesTableBody button');
    await page.waitForSelector('#paymentCaseModal.active');
    await page.click('#paymentCaseModal button');
    await nav.nth(5).click();
    await page.waitForSelector('#saveFaresButton:enabled');
    await page.fill('#dayFareInput','3200');
    await page.click('#saveFaresButton');
    await page.waitForSelector('#fareSettingsStatus:text("correctamente")');
    assert.deepEqual(fares,{day_amount:3200,night_amount:3500});
    for (const width of [1360,390]) {
      await page.setViewportSize({width,height:850});
      for (const i of [0,1,2,3,4,5]) {
        await nav.nth(i).click();
        const overflow = await page.evaluate(()=>document.documentElement.scrollWidth-innerWidth);
        assert.ok(overflow<=1,'overflow '+width+' tab '+i+' by '+overflow);
        if (process.env.ADMIN_SCREENSHOTS && i<2) await page.screenshot({path:process.env.ADMIN_SCREENSHOTS+'/'+width+'-'+i+'.png'});
      }
    }
    assert.deepEqual(errors,[]);
    console.log('Panel OK');
  } finally { await browser.close(); server.close(); }
})().catch(error=>{console.error(error); process.exitCode=1});
