local COLOR_PREFIX = Color(72, 72, 72)
local COLOR_WHITE = Color(255, 255, 255)
local COLOR_SYSTEM = Color(150, 210, 255)
local COLOR_JOINLEAVE = Color(160, 255, 160)

local irccolors = include("ircrelay/colors.lua")

local function NameColor(name)
	local sum = util.CRC(name)
	return irccolors.Colors[sum % 14 + 2]
end

net.Receive("ircrelay", function()
	local mode = net.ReadUInt(2)
	local nick, msg

	if mode == 1 then
		msg = net.ReadString()
	else
		nick = net.ReadString()
		msg = net.ReadString()
	end

	local args = {COLOR_PREFIX, "[IRC] "}

	if nick then
		local default = mode == 3 and COLOR_JOINLEAVE or COLOR_WHITE

		args[#args + 1] = mode == 2 and NameColor(nick) or COLOR_JOINLEAVE
		args[#args + 1] = nick
		args[#args + 1] = default
		args[#args + 1] = mode == 2 and ": " or " "

		for _, part in ipairs(irccolors.ParseString(msg, default)) do
			args[#args + 1] = part
		end
	else
		args[#args + 1] = COLOR_SYSTEM
		for _, part in ipairs(irccolors.ParseString(msg, COLOR_SYSTEM)) do
			args[#args + 1] = part
		end
	end

	chat.AddText(unpack(args))
end)
