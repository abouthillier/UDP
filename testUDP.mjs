#!/usr/bin/env node
/**
 * UDP CLI: multi-endpoint config and send (Node.js)
 * Usage: node testUDP.mjs <subcommand> [args...]
 *   newApp <name> [ip[:port]] ... [--] [msg1] [msg2] ...
 *   setIP <name> <ip[:port]> [ip2[:port]] ...
 *   addIP <name> <ip[:port]> [ip2[:port]] ...
 *   removeIP <name> <ip> [ip2] ...
 *   list [name]
 *   send <name> [msg] [--once <ip[:port]>]
 */

import dgram from 'dgram'
import fs from 'fs'
import path from 'path'
import { fileURLToPath } from 'url'

const __dirname = path.dirname(fileURLToPath(import.meta.url))
const DEFAULT_PORT = 48712
const CONFIG_FILE = 'apps.json'

function getConfigPath() {
	const base = process.env.UDP_CONFIG_DIR || __dirname
	return path.join(base, CONFIG_FILE)
}

function getConfig() {
	const p = getConfigPath()
	if (!fs.existsSync(p)) return {}
	try {
		const raw = fs.readFileSync(p, 'utf8')
		if (!raw.trim()) return {}
		return JSON.parse(raw)
	} catch {
		return {}
	}
}

function setConfig(config) {
	const p = getConfigPath()
	const obj = {}
	for (const [name, app] of Object.entries(config)) {
		obj[name] = {
			endpoints: app.endpoints || [],
			messages: app.messages || []
		}
	}
	fs.writeFileSync(p, JSON.stringify(obj, null, 2) + '\n', 'utf8')
}

function normalizeEndpoint(arg) {
	if (/^[^:]+:\d+$/.test(arg)) return arg
	return `${arg}:${DEFAULT_PORT}`
}

function parseEndpoint(endpoint) {
	const m = endpoint.match(/^([^:]+):(\d+)$/)
	if (m) return { host: m[1], port: parseInt(m[2], 10) }
	return { host: endpoint, port: DEFAULT_PORT }
}

function endpointMatchesIP(endpoint, ip) {
	const host = parseEndpoint(endpoint).host
	const match = ip.match(/^([^:]+)/)
	const ipHost = match ? match[1] : ip
	return host === ipHost
}

function sendUDP(host, port, message) {
	const buf = Buffer.from(message, 'utf8')
	const client = dgram.createSocket('udp4')
	return new Promise((resolve, reject) => {
		client.send(buf, 0, buf.length, port, host, (err) => {
			client.close()
			if (err) reject(err)
			else resolve()
		})
	})
}

// --- Subcommands ---

function cmdNewApp(args) {
	if (args.length === 0) {
		console.error('newApp requires <name>')
		process.exit(1)
	}
	const name = args[0]
	const endpoints = []
	const messages = []
	let i = 1
	let afterDash = false
	while (i < args.length) {
		if (args[i] === '--') {
			afterDash = true
			i++
			continue
		}
		if (afterDash) {
			messages.push(args[i])
		} else {
			endpoints.push(normalizeEndpoint(args[i]))
		}
		i++
	}
	const config = getConfig()
	config[name] = { endpoints, messages }
	setConfig(config)
	console.log(`Created app '${name}' with ${endpoints.length} endpoint(s)`)
}

function cmdSetIP(args) {
	if (args.length < 2) {
		console.error('setIP requires <name> and at least one <ip[:port]>')
		process.exit(1)
	}
	const name = args[0]
	const endpoints = args.slice(1).map(normalizeEndpoint)
	const config = getConfig()
	if (!config[name]) config[name] = { endpoints: [], messages: [] }
	config[name].endpoints = endpoints
	setConfig(config)
	console.log(`Set ${endpoints.length} endpoint(s) for '${name}'`)
}

function cmdAddIP(args) {
	if (args.length < 2) {
		console.error('addIP requires <name> and at least one <ip[:port]>')
		process.exit(1)
	}
	const name = args[0]
	const config = getConfig()
	if (!config[name]) config[name] = { endpoints: [], messages: [] }
	for (let i = 1; i < args.length; i++) {
		config[name].endpoints.push(normalizeEndpoint(args[i]))
	}
	setConfig(config)
	console.log(`Added endpoint(s) for '${name}'; total ${config[name].endpoints.length}`)
}

function cmdRemoveIP(args) {
	if (args.length < 2) {
		console.error('removeIP requires <name> and at least one <ip>')
		process.exit(1)
	}
	const name = args[0]
	const toRemove = args.slice(1)
	const config = getConfig()
	if (!config[name]) {
		console.log("App '" + name + "' not found")
		return
	}
	config[name].endpoints = config[name].endpoints.filter(
		(ep) => !toRemove.some((ip) => endpointMatchesIP(ep, ip))
	)
	setConfig(config)
	console.log(`Removed endpoint(s) for '${name}'; remaining ${config[name].endpoints.length}`)
}

function cmdList(args) {
	const config = getConfig()
	if (args.length >= 1) {
		const name = args[0]
		if (!config[name]) {
			console.error("App '" + name + "' not found")
			process.exit(1)
		}
		console.log('App:', name)
		console.log('  endpoints:', config[name].endpoints.join(', '))
		if (config[name].messages?.length) {
			console.log('  messages:', config[name].messages.join(', '))
		}
	} else {
		if (Object.keys(config).length === 0) {
			console.log('(no apps)')
			return
		}
		for (const [name, app] of Object.entries(config)) {
			console.log(`${name}: ${(app.endpoints || []).join(', ')}`)
		}
	}
}

async function cmdSend(args) {
	if (args.length === 0) {
		console.error('send requires <name>')
		process.exit(1)
	}
	const name = args[0]
	let msg = null
	let once = null
	let i = 1
	while (i < args.length) {
		if (args[i] === '--once') {
			i++
			if (i < args.length) {
				once = normalizeEndpoint(args[i])
				i++
			}
			continue
		}
		if (msg === null) msg = args[i]
		i++
	}

	const config = getConfig()
	if (!config[name]) {
		console.error("App '" + name + "' not found")
		process.exit(1)
	}
	const endpoints = once ? [once] : (config[name].endpoints || [])
	if (endpoints.length === 0) {
		console.error("No endpoints for '" + name + "'")
		process.exit(1)
	}
	if (msg === null && config[name].messages?.length > 0) {
		msg = config[name].messages[0]
	}
	if (!msg) {
		console.error("send requires a message or default messages for app '" + name + "'")
		process.exit(1)
	}

	for (const ep of endpoints) {
		const { host, port } = parseEndpoint(ep)
		await sendUDP(host, port, msg)
		console.log(`Sent '${msg}' to ${host}:${port}`)
	}
}

// --- Main ---

const argv = process.argv.slice(2)
const sub = argv[0]?.toLowerCase()
const remaining = argv.slice(1)

if (!sub) {
	console.log('Usage: node testUDP.mjs <subcommand> [args...]')
	console.log('  newApp <name> [ip[:port]] ... [--] [msg1] [msg2] ...')
	console.log('  setIP <name> <ip[:port]> [ip2[:port]] ...')
	console.log('  addIP <name> <ip[:port]> [ip2[:port]] ...')
	console.log('  removeIP <name> <ip> [ip2] ...')
	console.log('  list [name]')
	console.log('  send <name> [msg] [--once <ip[:port]>]')
	process.exit(0)
}

const commands = {
	newapp: () => cmdNewApp(remaining),
	setip: () => cmdSetIP(remaining),
	addip: () => cmdAddIP(remaining),
	removeip: () => cmdRemoveIP(remaining),
	list: () => cmdList(remaining),
	send: async () => await cmdSend(remaining)
}

const fn = commands[sub]
if (!fn) {
	console.error('Unknown subcommand:', argv[0])
	process.exit(1)
}

;(async () => {
	try {
		await fn()
	} catch (err) {
		console.error(err)
		process.exit(1)
	}
})()
