'use strict';
'require view';
'require poll';
'require rpc';
'require dom';

const callSystemInfo = rpc.declare({
	object: 'system',
	method: 'info'
});

const callNetworkInterfaceDump = rpc.declare({
	object: 'network.interface',
	method: 'dump',
	expect: { interface: [] }
});

function getLanInterface(interfaces) {
	const list = Array.isArray(interfaces) ? interfaces :
		((interfaces && Array.isArray(interfaces.interface)) ? interfaces.interface : []);
	return list.find(function(iface) { return iface.interface === 'lan'; }) || null;
}

function formatDuration(seconds) {
	if (seconds == null || seconds < 0 || isNaN(seconds))
		return '-';
	return '%t'.format(seconds);
}

function formatLoad(info) {
	const load = (info && Array.isArray(info.load)) ? info.load : null;
	if (!load || load.length < 3)
		return '-';

	const values = load.slice(0, 3).map(function(value) { return Number(value); });
	if (values.some(function(value) { return !isFinite(value); }))
		return '-';

	return '%.2f, %.2f, %.2f'.format(
		values[0] / 65535.0,
		values[1] / 65535.0,
		values[2] / 65535.0
	);
}

function formatBytes(bytes) {
	if (bytes == null || isNaN(bytes) || bytes < 0)
		return '-';

	let value = Number(bytes);
	const units = [ 'B', 'KiB', 'MiB', 'GiB' ];
	let unit = 0;

	while (value >= 1024 && unit < units.length - 1) {
		value /= 1024;
		unit++;
	}

	return value.toFixed(unit ? 1 : 0) + ' ' + units[unit];
}

function getMemoryStatus(info) {
	const mem = (info && L.isObject(info.memory)) ? info.memory : null;
	const total = mem ? Number(mem.total) : NaN;
	if (!isFinite(total) || total <= 0)
		return { available: '-', used: '-' };

	let available = Number(mem.available);
	if (!isFinite(available) || available < 0)
		available = Number(mem.free || 0) + Number(mem.buffered || 0);
	if (!isFinite(available) || available < 0)
		available = 0;
	if (available > total)
		available = total;

	const used = total - available;
	const availablePercent = Math.round(available * 100 / total);
	const usedPercent = 100 - availablePercent;

	return {
		available: '%s / %s (%d%%)'.format(formatBytes(available), formatBytes(total), availablePercent),
		used: '%s / %s (%d%%)'.format(formatBytes(used), formatBytes(total), usedPercent)
	};
}

function formatLeaseRemaining(iface) {
	const data = (iface && L.isObject(iface.data)) ? iface.data : {};
	const leasetime = Number(data.leasetime);
	const uptime = Number(iface && iface.uptime);
	if (!isFinite(leasetime) || leasetime <= 0 || !isFinite(uptime))
		return '-';
	const remaining = leasetime - (uptime % leasetime);
	return formatDuration(remaining > 0 ? remaining : leasetime);
}

function getGateway(iface) {
	const routes = (iface && Array.isArray(iface.route)) ? iface.route : [];
	for (const route of routes) {
		if (route && route.target === '0.0.0.0' && route.mask === 0 && route.nexthop)
			return route.nexthop;
	}
	return '-';
}

function getAddresses(iface) {
	const addrs = (iface && Array.isArray(iface['ipv4-address'])) ? iface['ipv4-address'] : [];
	if (!addrs.length)
		return '-';
	return addrs.map(function(addr) {
		return '%s/%s'.format(addr.address, addr.mask);
	}).join(', ');
}

function getValues(info, dump) {
	const iface = getLanInterface(dump);
	const data = (iface && L.isObject(iface.data)) ? iface.data : {};
	const dns = (iface && Array.isArray(iface['dns-server'])) ? iface['dns-server'] : [];
	const leasetime = Number(data.leasetime);
	const memory = getMemoryStatus(info);

	return {
		uptime: (info && info.uptime != null) ? formatDuration(Number(info.uptime)) : '-',
		load_average: formatLoad(info),
		memory_available: memory.available,
		memory_used: memory.used,
		interface: iface ? '%s (%s)'.format(iface.interface, iface.up ? _('Up') : _('Down')) : _('Not found'),
		protocol: (iface && iface.proto) ? String(iface.proto).toUpperCase() : '-',
		ipv4: getAddresses(iface),
		gateway: getGateway(iface),
		dns: dns.length ? dns.join(', ') : '-',
		dhcp_server: data.dhcpserver || '-',
		dhcp_hostname: data.hostname || '-',
		lease_time: (isFinite(leasetime) && leasetime > 0) ? formatDuration(leasetime) : '-',
		lease_remaining: formatLeaseRemaining(iface),
		interface_uptime: iface ? formatDuration(Number(iface.uptime)) : '-'
	};
}

return view.extend({
	load: function() {
		return Promise.all([
			L.resolveDefault(callSystemInfo(), {}),
			L.resolveDefault(callNetworkInterfaceDump(), [])
		]);
	},

	render: function(data) {
		let values = getValues(data[0], data[1]);
		const cells = {};

		const systemRows = [
			[ 'uptime', _('Uptime') ],
			[ 'load_average', _('Load Average') ],
			[ 'memory_available', _('Memory Available') ],
			[ 'memory_used', _('Memory Used') ]
		];

		const networkRows = [
			[ 'interface', _('Interface') ],
			[ 'protocol', _('Protocol') ],
			[ 'ipv4', _('IPv4 Address') ],
			[ 'gateway', _('Gateway') ],
			[ 'dns', _('DNS Servers') ],
			[ 'dhcp_server', _('DHCP Server') ],
			[ 'dhcp_hostname', _('DHCP Hostname') ],
			[ 'lease_time', _('Lease Time') ],
			[ 'lease_remaining', _('Lease Remaining') ],
			[ 'interface_uptime', _('Interface Uptime') ]
		];

		function createTable(rows) {
			const table = E('table', { 'class': 'table' });

			for (const [ key, label ] of rows) {
				const valueCell = E('td', { 'class': 'td left' }, [ values[key] || '-' ]);
				cells[key] = valueCell;
				table.appendChild(E('tr', { 'class': 'tr' }, [
					E('td', { 'class': 'td left', 'width': '33%' }, [ label ]),
					valueCell
				]));
			}

			return table;
		}

		const viewNode = E('div', { 'class': 'cbi-map' }, [
			E('h2', _('Device Info')),
			E('div', { 'class': 'cbi-map-descr' },
				_('Current system uptime, load average, memory usage and LAN IPv4/DHCP lease information.')),
			E('div', { 'class': 'cbi-section' }, [
				E('h3', _('System')),
				createTable(systemRows)
			]),
			E('div', { 'class': 'cbi-section' }, [
				E('h3', _('LAN / DHCP')),
				createTable(networkRows)
			])
		]);

		poll.add(function() {
			return Promise.all([
				L.resolveDefault(callSystemInfo(), {}),
				L.resolveDefault(callNetworkInterfaceDump(), [])
			]).then(function(latest) {
				values = getValues(latest[0], latest[1]);
				for (const key in cells)
					dom.content(cells[key], [ values[key] || '-' ]);
			});
		});

		return viewNode;
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
