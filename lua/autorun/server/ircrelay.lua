AddCSLuaFile("ircrelay/colors.lua")

ircrelay = ircrelay or {}
local _M = ircrelay

function _M.Log(...)
	Msg("[IRC] ")
	print(...)
end
local Log = _M.Log

if not util.IsBinaryModuleInstalled("selenite") then
	Log("Selenite is required to run the IRC relay: https://github.com/blueshank-gh/selenite")
	return
end
if not selenite then require("selenite") end

if not selenite then
	Log("Failed to load Selenite")
	return
end

if not file.Exists("cfg/ircrelay.cfg", "MOD") then
	Log("No config file is present")
	return
end

_M.Config = {
	Host = nil,
	Port = "6697",
	UseTLS = true,
	VerifyTLS = true,
	ServerPassword = nil,

	Nick = nil,
	Username = nil,
	Password = nil,
	AuthMethod = "off",
	Channel = nil,
	ChannelPassword = nil,

	UsePlayerColors = false,
	UseTeamColors = false,
	UseHexColors = false,
	RelayTeamChat = true,
}
local Config = _M.Config

local VALID_AUTH = {
	off = true,
	sasl = true,
	nickserv = true,
}

local SWITCH_ParseConfig = {
	AuthMethod = function(v)
		if not VALID_AUTH then
			Log("Unknown value for AuthMethod:", v)
		else
			Config.AuthMethod = v
		end
	end,
}
local function mkString(k)
	SWITCH_ParseConfig[k] = function(v)
		if v ~= "" then
			Config[k] = v
		end
	end
end
local function mkBool(k)
	SWITCH_ParseConfig[k] = function(v)
		Config[k] = tobool(v)
	end
end

mkString("Host")
mkString("Port")
mkBool("UseTLS")
mkBool("VerifyTLS")
mkString("ServerPassword")
mkString("Nick")
mkString("Username")
mkString("Password")
mkString("Channel")
mkString("ChannelPassword")
mkBool("UsePlayerColors")
mkBool("UseTeamColors")
mkBool("UseHexColors")
mkBool("RelayTeamChat")

function _M.ParseConfig()
	---@class File
	local cfg = file.Open("cfg/ircrelay.cfg", "r", "MOD")
	if not cfg then
		_M.Log("Failed to open config file")
		return
	end

	local line = cfg:ReadLine()
	while line ~= nil do
		line = line:Trim()

		if line:match("^#") or line == "" then
			-- noop
		else
			local split = string.Explode("=", line)
			local k, v = split[1], split[2]

			local cb = SWITCH_ParseConfig[k]

			if cb then
				cb(v)
			else
				Log(string.format("Unknown config key %q", k))
			end
		end

		line = cfg:ReadLine()
	end

	if Config.Port == "6667" then
		Config.UseTLS = false
	end
end
_M.ParseConfig()

if Config.Host == nil then
	Log("Host not set, not continuing")
	return
end
if Config.Nick == nil then
	Log("Nick not set, not continuing")
	return
end
if Config.Username == nil then
	Log("Username not set, not continuing")
	return
end
if Config.Channel == nil then
	Log("No channel to join, not continuing")
	return
end

local DEBUG = CreateConVar("ircrelay_debug", "0")
local TAG = "ircrelay"

local irccolors = include("ircrelay/colors.lua")

util.AddNetworkString(TAG)
function _M.BroadcastSystem(str)
	net.Start(TAG)
	net.WriteUInt(1, 2)
	net.WriteString(str)
	net.Broadcast()
end
function _M.BroadcastMessage(nick, str)
	net.Start(TAG)
	net.WriteUInt(2, 2)
	net.WriteString(nick)
	net.WriteString(str)
	net.Broadcast()
end
function _M.BroadcastJoinleave(nick, str)
	net.Start(TAG)
	net.WriteUInt(3, 2)
	net.WriteString(nick)
	net.WriteString(str)
	net.Broadcast()
end

_M.Util = {}
local Util = _M.Util

---Adds a zero-width space to prevent pinging
---@param name string
---@return string
function Util.SafeName(name)
	return utf8.sub(name, 1, 1) .. "\xE2\x80\x8B" .. utf8.sub(name, 2)
end

---Returns a number between 2 and 14 (excludes black and white colors)
---@param name string
---@return number
function Util.NameColor(name)
	local sum = util.CRC(name)
	return sum % 14 + 2
end

function Util.PlayerColor(ply)
	local name = ply:Nick()
	local bot = ply:IsBot()
	local color = Util.NameColor(name)
	local tcol = team.GetColor(ply:Team())
	if Config.UsePlayerColors then
		local pcol = bot and tcol or ply:GetPlayerColor():ToColor()
		if Config.UseHexColors then
			color = pcol:ToHex():gsub("^#", "\x04")
		else
			color = irccolors.ToIRC(pcol)
		end
	elseif Config.UseTeamColors then
		if Config.UseHexColors then
			color = tcol:ToHex():gsub("^#", "\x04")
		else
			color = irccolors.ToIRC(tcol)
		end
	end

	return color
end

_M.Connection = _M.Connection or {
	_sock = nil,
	_realnick = Config.Nick,

	Ready = false,
	FirstReady = false,
}
local Connection = _M.Connection

local MAX_LINE_LENGTH = 400
function Connection:SendMessage(cmd, args, msg)
	local line = cmd
	if msg ~= nil then
		if args ~= nil then
			line = line .. " " .. args .. " :" .. msg
		else
			line = line .. " :" .. msg
		end
	elseif args ~= nil then
		line = line .. " " .. args
	end
	line = line .. "\r\n"

	if #line > MAX_LINE_LENGTH then
		-- TODO?
	end

	if DEBUG:GetBool() then
		Log("Sending message:", line:Trim())
	end
	self._sock:send(line)
end

function Connection:ReadMessage(str)
	local client = str:match("^:([a-zA-Z0-9!@%.%-]+) ")
	if client then
		str = str:sub(#client + 2):Trim()
	end

	local cmd, args, msg
	if str:find(" :") then
		cmd, args, msg = str:match("^([A-Z0-9]+ )(.-):(.*)$")
	else
		cmd, args = str:match("^([A-Z0-9]+ )(.+)$")
	end
	if cmd then
		cmd = cmd:Trim()
	end
	if args then
		args = args:Trim()
		if args == "" then args = nil end
	end

	return client, cmd, args, msg
end

local function cmdStatus(channel)
	local realtime = string.FormattedTime(RealTime())
	local curtime = string.FormattedTime(CurTime())

	local uptime = string.format("%02i:%02i", realtime.m, realtime.s)
	if realtime.h > 0 then
		uptime = string.format("%02i:", realtime.h) .. uptime
	end
	local mapuptime = string.format("%02i:%02i", curtime.m, curtime.s)
	if curtime.h > 0 then
		mapuptime = string.format("%02i:", curtime.h) .. mapuptime
	end

	local str = string.format("\x1d%s\x1d - %s - %s", GetHostName(), game.GetMap(), GAMEMODE.Name)
	local str2 = string.format("%d/%d players - uptime: %s, map: %s - steam://connect/%s",
		player.GetCount() + player.GetCountConnecting(), game.MaxPlayers(), uptime, mapuptime, game.GetIPAddress())

	Connection:SendMessage("PRIVMSG", channel, str)
	Connection:SendMessage("PRIVMSG", channel, str2)
end

local function cmdPlayers(channel)
	if player.GetCount() == 0 then
		Connection:SendMessage("PRIVMSG", channel, "\x1dNothing but us chickens...\x1d")
		return
	end

	local plys = {}
	for _, ply in player.Iterator() do
		local name = ply:Nick()
		local color = Util.PlayerColor(ply)

		plys[#plys + 1] = string.format(string.sub(color, 1, 1) == "\x04" and "%s%s\x0f" or "\x03%0d%s\x0f", color, Util.SafeName(name))
	end

	Connection:SendMessage("PRIVMSG", channel, table.concat(plys, ", "))
end

function Connection:_ProcessLines(lines)
	local IN_DEBUG = DEBUG:GetBool()

	for _, line in ipairs(lines) do
		local client, cmd, args, msg = self:ReadMessage(line)

		if cmd == nil and IN_DEBUG then
			Log(string.format("Got message with no command: %q", line))
		else
			if cmd == "CAP" and args and msg then
				if args:find("LS") then -- Server replied to LS 302
					if IN_DEBUG then
						Log("Capabilities from server:", msg)
					end

					local caps = {}

					if msg:find("sasl") then
						table.insert(caps, "sasl")
					end
					if msg:find("multi%-prefix") then -- Unused currently but "good practice"
						table.insert(caps, "multi-prefix")
					end
					if msg:find("message%-tags") then -- Not implemented (server I'm testing on doesn't support)
						table.insert(caps, "message-tags")
					end

					if #caps > 0 then -- Request capabilities
						self:SendMessage("CAP", "REQ", table.concat(caps, " "))
					else -- End capabilities
						self:SendMessage("CAP", "END")
					end
				elseif args:find("ACK") then -- Server acknowledged or capabilities
					if IN_DEBUG then
						Log("Capabilities acknowledged")
					end

					if Config.AuthMethod == "sasl" then
						self:SendMessage("AUTHENITCATE", "PLAIN")
					else
						self:SendMessage("CAP", "END")
					end
				end
			elseif cmd == "AUTHENITCATE" and msg == "+" then -- SASL
				self:SendMessage("AUTHENITCATE", util.Base64Encode(Config.Password, true))
			elseif cmd == "903" then -- SASL success
				self:SendMessage("CAP", "END")
			elseif cmd == "PING" and msg then -- Reply to pings
				self:SendMessage("PONG", nil, msg)
			elseif cmd == "ERROR" then -- Server sent an error, reconnect
				Log("Server gave us an error:", msg or "<no message>")
				self:Connect()
			elseif cmd == "001" and args then -- RPL_WELCOME, used to get what the server sanitized our nick to
				self._realnick = args
			elseif cmd == "005" then -- RPL_ISUPPORT, used as the ready event
				if not self.Ready then -- Servers send "at least one"
					self.Ready = true

					if Config.AuthMethod == "nickserv" then
						self:SendMessage("PRIVMSG", "NickServ", "IDENTIFY " .. Config.Password)
					end

					-- Set bot mode
					self:SendMessage("MODE", self._realnick .. " +B")

					-- Join channel
					local chstr = Config.Channel
					if Config.ChannelPassword then
						chstr = chstr .. " " .. Config.ChannelPassword
					end
					self:SendMessage("JOIN", chstr)

					Log("Connected")
					_M.BroadcastSystem("Connected")

					if not self.FirstReady then
						self.FirstReady = true

						selenite.util.sleep(0.05)
						self:SendMessage("PRIVMSG", Config.Channel, string.format("\x01ACTION Server is on map %s\x01", game.GetMap()))
					end
				end
			elseif client then
				local nick = string.Explode("!", client)[1]

				if nick ~= self._realnick then
					if cmd == "PRIVMSG" and args then
						if args == Config.Channel and msg then -- Channel messages
							if IN_DEBUG then
								Log(string.format("Message - %s: %s", nick, msg))
							end

							local action = msg:match("^\x01ACTION (.-)\x01$") -- /me
							if action then
								_M.BroadcastSystem(string.format("*** %s %s", nick, action))
							else
								_M.BroadcastMessage(nick, msg)
							end

							if msg == ".status" then
								cmdStatus(Config.Channel)
							elseif msg == ".players" then
								cmdPlayers(Config.Channel)
							end
						elseif args == self._realnick and msg then
							-- allow status/players over PMs
							if msg == ".status" then
								Log(string.format("%s requesting status over PMs", nick))
								cmdStatus(nick)
							elseif msg == ".players" then
								Log(string.format("%s requesting players over PMs", nick))
								cmdPlayers(nick)
							else
								-- TODO: some sort of linking system and allow admin only commands? idk

								local ctcp = msg:match("^\1(.-)\1$")
								if ctcp then
									if ctcp == "VERSION" then
										self:SendMessage("NOTICE", nick, "\x01VERSION ircrelay (https://github.com/wrldspawn/gm-ircrelay)\x01")
									elseif ctcp == "SOURCE" then
										self:SendMessage("NOTICE", nick, "\x01SOURCE https://github.com/wrldspawn/gm-ircrelay\x01")
									else
										if IN_DEBUG then
											Log(string.format("Unknown CTCP: %q from %s", ctcp, client))
										end
									end
								end
							end
						elseif not args:sub(1, 1) == "#" then
							if IN_DEBUG then
								Log(string.format("Unknown PRIVMSG: %q - %q - %q - %q", client, cmd, args, msg))
							end
						end
					elseif cmd == "JOIN" and msg == Config.Channel then
						_M.BroadcastJoinleave(nick, "has joined the channel")
					elseif (cmd == "PART" and args == Config.Channel) or cmd == "QUIT" then
						local m = "has left the channel"
						if msg and msg ~= "" then
							m = m .. string.format(" (%s)", msg)
						end
						_M.BroadcastJoinleave(nick, m)
					else
						if IN_DEBUG then
							Log(string.format("Unhandled message: %q - %q - %q - %q", client, cmd, args, msg))
						end
					end
				end
			else
				if IN_DEBUG then
					Log(string.format("Unhandled message: %q - %q - %q - %q", client, cmd, args, msg))
				end
			end
		end
	end
end

function Connection:Connect()
	if self._sock ~= nil then
		Log("Reconnecting")
		_M.BroadcastSystem("Lost connection to server")

		self:SendMessage("QUIT", nil, "Reloading...")
		selenite.util.sleep(0.05)
		self._sock:close()
	end

	self.Ready = false
	self._realnick = Config.Nick

	local sock, err = selenite.raw.tcp_connect(Config.Host, Config.Port, {
		on_connect = function(s)
			Log(string.format("Connecting to %s:%s...", Config.Host, Config.Port))

			self:SendMessage("CAP", "LS 302")
			if Config.ServerPassword then
				self:SendMessage("PASS", Config.ServerPassword)
			end
			self:SendMessage("NICK", Config.Nick)
			self:SendMessage("USER", Config.Username .. " 0 *", "A Garry's Mod Server")
		end,
		on_data = function(s, chunk)
			local lines = string.Explode("\r\n", chunk:Trim())

			xpcall(Connection._ProcessLines, function(err)
				Log("Failed to process lines:", err)
			end, Connection, lines)
		end,
		on_error = function(s, err)
			Log("Socket Error:", err.code, err.message)
			Connection:Connect()
		end,
	}, {
		tls = Config.UseTLS,
		verify_tls = Config.VerifyTLS,
	})
	assert(sock ~= nil, "[IRC] Failed to create socket: " .. tostring(err))
	self._sock = sock
end

-- selenite pump
hook.Add("Think", TAG, function()
	selenite.runtime()
	selenite.util.sleep(0.001)
end)

hook.Add("ShutDown", TAG, function()
	if Connection.Ready then
		Connection:SendMessage("QUIT", nil, "Server shutting down or changing map...")
		selenite.util.sleep(0.05)
		Connection._sock:close()
	end

	hook.Remove("Think", TAG)
	Connection._sock = nil
end)

local TEAM_PREFIX = "\x0f\x0303 (TEAM)"
hook.Add("PlayerSay", TAG, function(ply, text, isTeam, ...)
	if not Connection.Ready then return end

	local ret = hook.Run("ShouldIRCRelay", ply, text, isTeam, ...)
	if ret == false then return end

	if isTeam and not Config.RelayTeamChat then return end

	local name = ply:Nick()
	local color = Util.PlayerColor(ply)

	if text:lower():sub(1, 4) == "!irc" then
		_M.BroadcastSystem(string.format("%s on %s:%s", Config.Channel, Config.Host, Config.Port))
	end

	local action = false
	if text:find("^/me ") then
		action = true
		text = text:sub(5)
	end

	-- FIXME: clean this up
	local str = string.format(string.sub(color, 1, 1) == "\x04" and "\x02%s<%s>%s\x0f %s" or "\x02\x03%0d<%s>%s\x0f %s",
		color, Util.SafeName(name), isTeam and TEAM_PREFIX or "", text)
	if action then
		str = "\x01ACTION " .. str .. "\x01"
	end

	Connection:SendMessage("PRIVMSG", Config.Channel, str)
end)

_M.ConnectTimes = {}
local ConnectTimes = _M.ConnectTimes

gameevent.Listen("player_connect")
hook.Add("player_connect", TAG, function(data)
	if not Connection.Ready then return end
	if tobool(data.bot) then return end

	ConnectTimes[data.userid] = {
		Connect = SysTime(),
	}

	local name = data.name
	local color = Util.NameColor(name)
	if Config.UsePlayerColors or Config.UseTeamColors then
		color = 2
	end
	local str = string.format("\x0303+ \x02\x03%0d%s\x0f \x0314\x1d(%s)\x0f is connecting", color, Util.SafeName(name), data.networkid)

	Connection:SendMessage("PRIVMSG", Config.Channel, str)
end)
hook.Add("ClientSignOnStateChanged", TAG, function(uid, old)
	if old == SIGNONSTATE_CHANGELEVEL then
		if not ConnectTimes[uid] then
			ConnectTimes[uid] = {}
		end
		ConnectTimes[uid].Connect = SysTime()
	end
end)

gameevent.Listen("player_disconnect")
hook.Add("player_disconnect", TAG, function(data)
	local uid = data.userid
	local gaveup = false

	local time = ConnectTimes[uid]
	if time then
		if not time.Spawned then
			gaveup = true
		end
		ConnectTimes[uid] = nil
	end

	local reason = gaveup and "gave up connecting" or "disconnected"
	if data.reason ~= "Disconnect by user." then
		reason = reason .. string.format(" \x1d(%s)\x1d", data.reason:Trim():gsub("\n", " "))
	end

	local name = data.name
	local color = Util.NameColor(name)
	if Config.UsePlayerColors or Config.UseTeamColors then
		color = gaveup and 8 or 2
	end
	local ply = Player(uid)
	if ply and ply:IsValid() then
		name = ply:Nick()
		color = Util.PlayerColor(ply)
	end

	-- FIXME: clean this up
	local str = string.format(string.sub(color, 1, 1) == "\x04" and "\x0304- \x02%s%s\x0f \x0314\x1d(%s)\x0f %s" or "\x0304- \x02\x03%0d%s\x0f \x0314\x1d(%s)\x0f %s",
		color, Util.SafeName(name), data.networkid, reason)

	Connection:SendMessage("PRIVMSG", Config.Channel, str)
end)

hook.Add("PlayerInitialSpawn", TAG, function(ply)
	local delta
	if not ply:IsBot() then
		local uid = ply:UserID()
		if not ConnectTimes[uid] then
			ConnectTimes[uid] = {}
		end
		local time = ConnectTimes[uid]
		time.Spawned = SysTime()

		delta = math.ceil(time.Spawned - (time.Connect or time.Spawned))
	end

	timer.Simple(0, function() -- wait a frame for validity
		local name = ply:Nick()
		local color = Util.PlayerColor(ply)

		-- FIXME: clean this up
		local str = string.format(string.sub(color, 1, 1) == "\x04" and "\x0303\xE2\x96\xB8 \x02%s%s\x0f \x0314\x1d(%s)\x0f has spawned" or
			"\x0303\xE2\x96\xB8 \x02\x03%0d%s\x0f \x0314\x1d(%s)\x0f has spawned", color, Util.SafeName(name), ply:SteamID())
		if delta then
			str = str .. string.format(" \x1d(in %ds)\x0f", delta)
		end

		Connection:SendMessage("PRIVMSG", Config.Channel, str)
	end)
end)

Connection:Connect()
