// SPDX-License-Identifier: GPL-2.0-only
'use strict';
'require form';
'require network';

return network.registerProtocol('amneziawg', {
	getI18n: function() { return _('AmneziaWG (userspace)'); },
	getIfname: function() { return 'awg_' + this.sid; },
	isFloating: function() { return true; },
	isVirtual: function() { return true; },
	getDevices: function() { return null; },
	containsDevice: function(device) { return network.getIfnameOf(device) === this.getIfname(); },

	renderFormOptions: function(section) {
		section.taboption('general', form.DummyValue, '_profile', _('Profile file'),
			_('Install the root-readable awg configuration over SSH before starting this interface.'))
			.default = '/etc/amneziawg/' + this.sid + '.conf';

		const addresses = section.taboption('general', form.DynamicList, 'addresses', _('Tunnel IP addresses'));
		addresses.datatype = 'or(cidr4,cidr6)';
		addresses.rmempty = false;

		const underlay = section.taboption('advanced', form.Value, 'underlay', _('Uplink interface'),
			_('OpenWrt logical interface used to reach the remote UDP endpoint. Leave empty to use the current route.'));
		underlay.placeholder = 'wan';
		underlay.datatype = 'uciname';

		const mtu = section.taboption('advanced', form.Value, 'mtu', _('MTU'));
		mtu.placeholder = '1420';
		mtu.datatype = 'range(576,9000)';

		const routes = section.taboption('advanced', form.Flag, 'route_allowed_ips', _('Install routes for allowed IPs'));
		routes.default = routes.disabled;
	}
});
