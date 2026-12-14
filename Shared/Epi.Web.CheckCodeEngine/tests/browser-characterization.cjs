'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');

const product = process.argv[2];
if (!['WebEnter', 'WebSurvey'].includes(product)) {
    throw new Error('Expected WebEnter or WebSurvey.');
}
const productRoot = path.resolve(__dirname, '..', '..', '..', product);
const scripts = path.join(productRoot, 'Epi.Web', 'Scripts');
const { chromium } = require(path.join(productRoot, 'eng', 'browser-tests', 'node_modules', 'playwright'));

async function characterize(browser, runtime, mobile, culture) {
    const context = await browser.newContext({ locale: culture, timezoneId: 'UTC', serviceWorkers: 'block' });
    try {
        const page = await context.newPage();
        const errors = [];
        page.on('pageerror', error => errors.push(error.message));
        await page.clock.install({ time: new Date('2026-03-20T12:00:00Z') });
        await page.setContent(`<!doctype html><html><body>
            ${mobile ? '<input id="IsMobile" value="true">' : ''}
            <input id="CurrentCultureDateFormat" value="${culture === 'fr-FR' ? 'dd/MM/yyyy' : 'M/d/yyyy'}">
            <input id="mvcdynamicfield_number" type="text">
            <textarea id="mvcdynamicfield_text"></textarea>
            <input id="mvcdynamicfield_date" type="text">
            <input id="mvcdynamicfield_mirror" type="text" value="original">
            <input id="mvcdynamicfield_cmd" type="text" value="original">
            <div id="mvcdynamicfield_text_fieldWrapper"></div>
        </body></html>`);
        await page.addScriptTag({ path: path.join(scripts, product === 'WebEnter' ? 'jquery-report-3.8.0.min.js' : 'jquery-report-3.8.0.js') });
        await page.addScriptTag({ path: path.join(scripts, product === 'WebEnter' ? 'jquery-ui-report-1.13.3.min.js' : 'jquery-ui-report-1.13.3.js') });
        await page.addScriptTag({ path: path.join(scripts, runtime) });
        const actual = await page.evaluate(({ product, runtime, culture, mobile }) => {
            const dateFormat = culture === 'fr-FR' ? 'dd/MM/yyyy' : 'M/d/yyyy';
            const separator = culture === 'fr-FR' ? ',' : '.';
            const engine = new CCE_Context();
            engine.define('number', 'numeric', 'datasource', '', '');
            engine.define('text', 'textbox', 'datasource', '', '');
            engine.define('date', 'datepicker', 'datasource', '', '');
            engine.define('mirror', 'mirrorfield', 'datasource', '', '');
            engine.define('cmd', 'commandbutton', 'datasource', '', '');
            let missingNumberSeparatorError = null;
            if (product === 'WebSurvey' && runtime === 'MobileCheckCodeEngine.js') {
                try {
                    engine.setValue('number', 12.5, dateFormat, separator);
                } catch (error) {
                    missingNumberSeparatorError = error.name;
                }
            }
            window.NumberSep = separator;
            const number = document.getElementById('mvcdynamicfield_number');
            number.value = '12.5';
            const dot = engine.getValue('number');
            number.value = '12,5';
            const comma = engine.getValue('number');
            const commaIsNaN = Number.isNaN(comma);
            engine.setValue('text', 'A "quote"\nnext', dateFormat, separator);
            engine.setValue('mirror', 'changed', dateFormat, separator);
            engine.setValue('cmd', 'pressed', dateFormat, separator);
            number.value = '';
            engine.setValue('number', 12.5, dateFormat, separator);
            const assignedNumber = number.value;
            const date = document.getElementById('mvcdynamicfield_date');
            date.value = culture === 'fr-FR' ? '06/05/2026' : '05/06/2026';
            const dateValue = engine.getValue('date');
            if (product === 'WebSurvey' && runtime !== 'MobileCheckCodeEngine.js' && !mobile) {
                jQuery(date).datepicker();
            }
            engine.setValue('date', product === 'WebSurvey' ? date.value : new Date(2026, 4, 6).getTime(),
                dateFormat, separator);
            return {
                dot, comma, commaIsNaN, assignedNumber, missingNumberSeparatorError,
                text: document.getElementById('mvcdynamicfield_text').value,
                mirror: document.getElementById('mvcdynamicfield_mirror').value,
                command: document.getElementById('mvcdynamicfield_cmd').value,
                dateValue: dateValue instanceof Date ? dateValue.toISOString() : dateValue,
                assignedDate: date.value
            };
        }, { product, runtime, culture, mobile });
        assert.equal(actual.dot, 12.5, `${runtime} ${culture}: dot decimal`);
        if (product === 'WebSurvey') {
            assert.equal(actual.comma, 12.5, `${runtime} ${culture}: comma decimal`);
        } else if (runtime === 'MobileCheckCodeEngine.js') {
            assert.equal(actual.commaIsNaN, true, `${runtime} ${culture}: comma decimal`);
        } else {
            assert.equal(actual.comma, null, `${runtime} ${culture}: comma decimal`);
        }
        assert.equal(actual.text, 'A "quote"\nnext', `${runtime} ${culture}: text assignment`);
        assert.equal(actual.mirror, product === 'WebSurvey' && runtime !== 'MobileCheckCodeEngine.js' ? 'original' : 'changed',
            `${runtime} ${culture}: mirror assignment`);
        assert.equal(actual.command, 'pressed', `${runtime} ${culture}: command assignment`);
        const expectedNumber = product === 'WebSurvey'
            ? runtime === 'MobileCheckCodeEngine.js' ? '' : culture === 'fr-FR' ? '12,5' : '12.5'
            : '12.5';
        assert.equal(actual.assignedNumber, expectedNumber, `${runtime} ${culture}: numeric assignment`);
        assert.equal(actual.missingNumberSeparatorError,
            product === 'WebSurvey' && runtime === 'MobileCheckCodeEngine.js' ? 'ReferenceError' : null,
            `${runtime} ${culture}: missing global number separator`);
        const expectedDate = product === 'WebEnter'
            ? culture === 'fr-FR' ? 1780617600000 : 1778025600000
            : runtime === 'MobileCheckCodeEngine.js'
                ? culture === 'fr-FR' ? '06/05/2026' : '05/06/2026'
                : '2026-05-06T00:00:00.000Z';
        assert.equal(actual.dateValue, expectedDate, `${runtime} ${culture}: date reading`);
        const expectedAssignedDate = product === 'WebEnter'
            ? runtime === 'MobileCheckCodeEngine.js' ? '3/20/2026' : '5/6/2026'
            : runtime === 'MobileCheckCodeEngine.js'
                ? culture === 'fr-FR' ? '06/05/2026' : '05/06/2026'
                : mobile ? '2026-05-06' : '03/20/2026';
        assert.equal(actual.assignedDate, expectedAssignedDate, `${runtime} ${culture}: date assignment`);
        assert.deepEqual(errors, [], `${runtime} ${culture}: browser errors`);
        console.log(`PASS: ${product} ${runtime} ${mobile ? 'mobile' : 'desktop'} ${culture} ${JSON.stringify(actual)}`);
    } finally {
        await context.close();
    }
}

async function main() {
    const browser = await chromium.launch({ channel: 'msedge', headless: true });
    try {
        const variants = product === 'WebEnter'
            ? [['CheckCodeEngine.js', false], ['CheckCodeEngine.js', true], ['MobileCheckCodeEngine.js', true]]
            : [['CheckCodeEngineV1.js', false], ['CheckCodeEngineV1.js', true],
                ['CheckCodeEngine.js', false], ['MobileCheckCodeEngine.js', true]];
        for (const [runtime, mobile] of variants) {
            for (const culture of ['en-US', 'fr-FR']) {
                await characterize(browser, runtime, mobile, culture);
            }
        }
    } finally {
        await browser.close();
    }
}

main().catch(error => {
    console.error(error);
    process.exitCode = 1;
});
