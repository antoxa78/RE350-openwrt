// Copyright (c) 2016, prpl Foundation
//
// Permission to use, copy, modify, and/or distribute this software for any purpose with or without
// fee is hereby granted, provided that the above copyright notice and this permission notice appear
// in all copies.
//
// THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES WITH REGARD TO THIS SOFTWARE
// INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE
// FOR ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES WHATSOEVER RESULTING FROM
// LOSS OF USE, DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION,
// ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.
//
// Author: Nils Koenig <openwrt@newk.it>
// JS version: Ramon van Gorkom 


'use strict';
'require view';
'require form';
'require fs';
'require uci';
'require dom';

function timeValidator(value, desc) {
	if (value !== null) {
		const matches = value.match(/^(\d\d?):(\d\d?)$/);
		if (matches) {
			const h = parseInt(matches[1], 10);
			const m = parseInt(matches[2], 10);
			if (h >= 0 && h <= 23 && m >= 0 && m <= 59) {
				return true;
			}
		}
	}
	return _('The value %s is invalid'.format(desc));
}

return view.extend({
	load: function() {
		return Promise.all([
			L.resolveDefault(fs.stat('/sbin/wifi'), null),
			L.resolveDefault(fs.stat('/usr/bin/wifi_schedule.sh'), null),
			L.resolveDefault(fs.exec_direct('/usr/bin/wifi_schedule.sh', [ 'getmodules' ]), null),
			L.resolveDefault(fs.stat('/usr/bin/iwinfo'), null)
		]);
	},


	render: function (data) {
		var m, s, o, oUnloadmodules, oModules;

		m = new form.Map('wifi_schedule', _('WiFi Schedule'), _('Control Wi-Fi immediately or schedule when it turns on and off.'));

		s = m.section(form.TypedSection, 'global', _('Manual control'),
			_('Apply an immediate Wi-Fi state change. These actions do not modify the saved schedule.'));
		s.optional = false;
		s.rmempty = false;
		s.anonymous = true;

		const renderManual = s.renderContents;
		s.renderContents = function(cfgsections, nodes) {
			const sectionEl = renderManual.call(this, cfgsections, nodes);
			sectionEl.classList.add('wifi-schedule-manual');
			return sectionEl;
		};

		o = s.option(form.Button, '', _('Activate Wi-Fi'));
		o.inputtitle = _('Activate now');
		o.inputstyle = 'positive';
		o.onclick = function (section, value) {
			fs.exec('/usr/bin/wifi_schedule.sh', ['start', 'manual']);
		}

		o = s.option(form.Button, '', _('Disable Wi-Fi gracefully'));
		o.inputtitle = _('Disable now');
		o.inputstyle = 'neutral';
		o.onclick = function (section, value) {
			fs.exec('/usr/bin/wifi_schedule.sh', ['stop', 'manual']);
		}

		o = s.option(form.Button, '', _('Force-disable Wi-Fi'));
		o.inputtitle = _('Force off');
		o.inputstyle = 'negative';
		o.onclick = function (section, value) {
			fs.exec('/usr/bin/wifi_schedule.sh', ['forcestop', 'manual']);
		}

		s = m.section(form.TypedSection, 'global', _('Global settings'),
			_('Configure the scheduler and optional power-saving behavior.'));
		s.optional = false;
		s.rmempty = false;
		s.anonymous = true;

		o = s.option(form.Flag, 'enabled', _('Enable Wi-Fi Schedule'));
		o.description = _('Master switch for all schedule events.');
		o.optional = false;
		o.rmempty = false;
		o.validate = function(section_id, value) {
			return value !== '1' || (data[0] && data[1]) ? true : _('Could not find required /usr/bin/wifi_schedule.sh or /sbin/wifi');
		};


		o = s.option(form.Flag, 'logging', _('Enable logging'));
		o.description = _('Write schedule actions to the system log.');
		o.optional = false;
		o.rmempty = false;
		o.default = 0;

		o = s.option(form.Flag, 'unload_modules', _('Unload Wi-Fi modules'));
		o.description = _('Experimental; saves power while Wi-Fi is off.');
		o.optional = false;
		o.rmempty = false;
		o.default = 0;

		o = s.option(form.TextValue, 'modules', _('Modules to unload'))
		o.depends('unload_modules', '1');
		o.wrap = 'off';
		o.rows = 10;
		o.cfgvalue = function (section) {
			let mod = uci.get('wifi_schedule', section, 'modules');
			if (!mod) mod = "";
			return mod.replace(/ /g, "\r\n");
		}
		o.write = function (section, value) {
			var valueList = value.replace(/[\r\n]+/g, " ").replace(/\s+$/, '');
			return uci.set('wifi_schedule', section, 'modules', valueList);
		}

		o = s.option(form.DummyValue, 'detectedmodules', _('Modules detected'));
		o.depends('unload_modules', '1');
		o.default = data[2];

		s = m.section(form.TypedSection, 'entry', _('Schedule events'),
			_('Each enabled event turns Wi-Fi on at its start time and off at its stop time. Events run only while Enable Wi-Fi Schedule is on; a stop time earlier than the start time ends on the next day.'));
		s.addremove = true;

		// Place the "add new schedule event" input/button in the normal
		// label/value column layout so it aligns with the Day(s) of Week
		// chooser and other fields instead of sitting at the page's left edge.
		const renderSectionAdd = s.renderSectionAdd;
		s.renderSectionAdd = function(extra_class) {
			const createEl = renderSectionAdd.call(this, extra_class);
			if (!createEl || !createEl.classList || !createEl.classList.contains('cbi-section-create'))
				return createEl;

			const nameInput = createEl.querySelector('.cbi-section-create-name');
			if (nameInput)
				nameInput.setAttribute('placeholder', _('Event name'));

			return E('div', { 'class': 'cbi-value wifi-schedule-add' }, [
				E('label', { 'class': 'cbi-value-title' }, [ _('Add event') ]),
				E('div', { 'class': 'cbi-value-field' }, [ createEl ])
			]);
		};

		// Move the "Force disabling..." flag from the bottom of each entry
		// onto the same line as "Enable mode".
		const renderContents = s.renderContents;
		s.renderContents = function(cfgsections, nodes) {
			const sectionEl = renderContents.call(this, cfgsections, nodes);
			const forceOpt = this.getOption('forcewifidown');

			// Move each entry's Delete button to the bottom of its group,
			// below the options and left-aligned with the entry heading.
			Array.from(sectionEl.children).forEach(function(removeEl) {
				if (!removeEl.classList || !removeEl.classList.contains('cbi-section-remove'))
					return;

				const heading = removeEl.nextElementSibling;
				if (!heading || heading.tagName !== 'H3')
					return;

				const node = heading.nextElementSibling;
				if (!node || !node.classList.contains('cbi-section-node'))
					return;

				removeEl.classList.remove('right');
				removeEl.classList.add('left');
				const deleteButton = removeEl.querySelector('button');
				if (deleteButton) {
					const deleteLabel = _('Delete event %s').format(heading.textContent);
					deleteButton.setAttribute('title', deleteLabel);
					deleteButton.setAttribute('aria-label', deleteLabel);
				}
				sectionEl.insertBefore(removeEl, node.nextElementSibling);
			});

			sectionEl.querySelectorAll('.cbi-section-node').forEach(function(node) {
				const enabledRow = node.querySelector('.cbi-value[data-name="enabled"]');
				const forceRow = node.querySelector('.cbi-value[data-name="forcewifidown"]');
				if (!enabledRow || !forceRow)
					return;

				const enabledField = enabledRow.querySelector('.cbi-value-field');
				const forceWidget = forceRow.querySelector('.cbi-value-field > .cbi-checkbox');
				if (!enabledField || !forceWidget)
					return;

				const forceInput = forceWidget.querySelector('input');
				forceWidget.classList.add('wifi-schedule-secondary-flag');
				enabledField.classList.add('wifi-schedule-flags');

				// Keep a data-field node bound to the option instance: LuCI
				// uses it for isActive()/checkDepends()/lookupOption(). Without
				// it the moved flag is treated as inactive and removed on save.
				const forceWrap = E('span', {
					'class': 'wifi-schedule-inline-wrap',
					'data-field': forceRow.getAttribute('data-field'),
					'data-name': 'forcewifidown'
				}, [
					forceWidget,
					E('label', {
						'class': 'wifi-schedule-inline-label',
						'for': forceInput ? forceInput.id : null
					}, [ _('Force Wi-Fi off even with connected clients') ])
				]);
				if (forceOpt)
					dom.bindClassInstance(forceWrap, forceOpt);
				enabledField.appendChild(forceWrap);
				forceRow.remove();
			});

			return sectionEl;
		};

		o = s.option(form.Flag, 'enabled', _('Enable event'));
		o.rmempty = false;
		o.optional = false;

		o = s.option(form.MultiValue, 'daysofweek', _('Days of week'));
		o.rmempty = false;
		o.optional = false;
		o.modalonly = true;
		o.multiple = true;
		o.size = 7;
		o.value('Monday',_('Monday'));
		o.value('Tuesday',_('Tuesday'));
		o.value('Wednesday',_('Wednesday'));
		o.value('Thursday',_('Thursday'));
		o.value('Friday',_('Friday'));
		o.value('Saturday',_('Saturday'));
		o.value('Sunday',_('Sunday'));
		o.write = function(section_id, value) {
			return this.super('write', [ section_id, L.toArray(value).join(' ') ]);
		};

		o = s.option(form.Value, 'starttime', _('Start Wi-Fi'));
		o.rmempty = false;
		o.optional = false;
		for (let hour = 0; hour <= 23; hour++) {
			o.value(`${hour.toString().padStart(2, '0')}:00`);
		}
		o.validate = function(section_id, value) {
			return timeValidator(value, _('Start Time'))
		};

		o = s.option(form.Value, 'stoptime', _('Stop Wi-Fi'));
		o.rmempty = false;
		o.optional = false;
		for (let hour = 0; hour <= 23; hour++) {
			o.value(`${hour.toString().padStart(2, '0')}:00`);
		}
		o.validate = function(section_id, value) {
			return timeValidator(value, _('Stop Time'))
		};

		o = s.option(form.Flag, 'forcewifidown', _('Force Wi-Fi off even with connected clients'));
		o.default = false;
		o.rmempty = false;
		o.validate = function(section_id, value) {
			return value !== '0' || data[3] ? true : _("Could not find required program /usr/bin/iwinfo");
		};

		if (!document.getElementById('wifi-schedule-add-style')) {
			document.head.appendChild(E('style', { 'id': 'wifi-schedule-add-style' }, [
				'#cbi-wifi_schedule .cbi-map-descr { color: var(--text-color-medium); margin-bottom: 16px; }',
				'#cbi-wifi_schedule .cbi-section-descr { color: var(--text-color-medium); margin: 0 0 12px; max-width: 760px; }',
				'#cbi-wifi_schedule .cbi-value { margin-bottom: 14px; }',
				'#cbi-wifi_schedule > .cbi-section + .cbi-section { border-top: 1px solid var(--border-color-high); margin-top: 20px; padding-top: 14px; }',
				'#cbi-wifi_schedule > .cbi-section > h3 { font-size: 16px; line-height: 22px; margin: 0 0 4px; }',
				'#cbi-wifi_schedule .wifi-schedule-manual .cbi-value { margin-bottom: 10px; align-items: center; }',
				'#cbi-wifi_schedule .wifi-schedule-manual .cbi-button { width: 120px; min-width: 120px; text-align: center; }',
				'#cbi-wifi_schedule-entry > .cbi-section-remove { margin-top: 6px; padding-left: 200px; text-align: left !important; }',
				'@media screen and (max-device-width: 600px) { #cbi-wifi_schedule-entry > .cbi-section-remove { padding-left: 0; } }',
				'#cbi-wifi_schedule-entry > .cbi-section-remove + h3 { border-top: 1px solid var(--border-color-high); margin-top: 18px; padding-top: 14px; }',
				'#cbi-wifi_schedule-entry > h3 + h3 { margin-top: 6px; }',
				'#cbi-wifi_schedule-entry .wifi-schedule-add { border-top: 1px solid var(--border-color-medium); margin-top: 18px; padding-top: 14px; margin-bottom: 0; }',
				'#cbi-wifi_schedule-entry .wifi-schedule-add .cbi-section-create { padding-left: 0; margin: 0; }',
				'#cbi-wifi_schedule-entry .wifi-schedule-add .cbi-section-create > div { margin-left: 0; }',
				'#cbi-wifi_schedule-entry .wifi-schedule-flags { display: flex; align-items: flex-start; flex-wrap: nowrap; gap: 8px 18px; }',
				'#cbi-wifi_schedule-entry .wifi-schedule-inline-wrap { display: inline-flex; align-items: flex-start; min-width: 0; }',
				'#cbi-wifi_schedule-entry .wifi-schedule-secondary-flag { margin-left: 0; flex: 0 0 auto; display: inline-flex; align-items: center; height: 30px; }',
				'#cbi-wifi_schedule-entry .wifi-schedule-inline-label { margin-left: 2px; padding-top: 6px; min-width: 0; font-size: 13px; line-height: 18px; color: var(--text-color-high); }'
			]));
		}

		return m.render()
	},
	handleSaveApply: function (ev, mode) {
		var Fn = L.bind(function() {
			fs.exec('/usr/bin/wifi_schedule.sh', ['cron']);
			document.removeEventListener('uci-applied',Fn);
		});
		document.addEventListener('uci-applied', Fn);
		this.super('handleSaveApply', [ev, mode]);
	},
});
