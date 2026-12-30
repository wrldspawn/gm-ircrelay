local _M = {}

local COLORS = {
	-- mIRC colors as base colors
	[0] = Color(255, 255, 255),
	Color(0, 0, 0),
	Color(0, 0, 127),
	Color(0, 147, 0),
	Color(255, 0, 0),
	Color(127, 0, 0),
	Color(156, 0, 156),
	Color(252, 127, 0),
	Color(255, 255, 0),
	Color(0, 252, 0),
	Color(0, 147, 147),
	Color(0, 255, 255),
	Color(0, 0, 252),
	Color(255, 0, 255),
	Color(127, 127, 127),
	Color(210, 210, 210),

	Color(71, 0, 0),
	Color(71, 33, 0),
	Color(71, 71, 0),
	Color(50, 71, 0),
	Color(0, 71, 0),
	Color(0, 71, 44),
	Color(0, 71, 71),
	Color(0, 39, 71),
	Color(0, 0, 71),
	Color(46, 0, 71),
	Color(71, 0, 71),
	Color(71, 0, 42),
	Color(116, 0, 0),
	Color(116, 58, 0),
	Color(116, 116, 0),
	Color(81, 116, 0),
	Color(0, 116, 0),
	Color(0, 116, 73),
	Color(0, 116, 116),
	Color(0, 64, 116),
	Color(0, 0, 116),
	Color(75, 0, 116),
	Color(116, 0, 116),
	Color(116, 0, 69),
	Color(181, 0, 0),
	Color(181, 99, 0),
	Color(181, 181, 0),
	Color(125, 181, 0),
	Color(0, 181, 0),
	Color(0, 181, 113),
	Color(0, 181, 181),
	Color(0, 99, 181),
	Color(0, 0, 181),
	Color(117, 0, 181),
	Color(181, 0, 181),
	Color(181, 0, 107),
	Color(255, 0, 0),
	Color(255, 140, 0),
	Color(255, 255, 0),
	Color(178, 255, 0),
	Color(0, 255, 0),
	Color(0, 255, 160),
	Color(0, 255, 255),
	Color(0, 140, 255),
	Color(0, 0, 255),
	Color(165, 0, 255),
	Color(255, 0, 255),
	Color(255, 0, 152),
	Color(255, 89, 89),
	Color(255, 180, 89),
	Color(255, 255, 113),
	Color(207, 255, 96),
	Color(111, 255, 111),
	Color(101, 255, 201),
	Color(109, 255, 255),
	Color(89, 180, 255),
	Color(89, 89, 255),
	Color(196, 89, 255),
	Color(255, 102, 255),
	Color(255, 89, 188),
	Color(255, 156, 156),
	Color(255, 211, 156),
	Color(255, 255, 156),
	Color(226, 255, 156),
	Color(156, 255, 156),
	Color(156, 255, 219),
	Color(156, 255, 255),
	Color(156, 211, 255),
	Color(156, 156, 255),
	Color(220, 156, 255),
	Color(255, 156, 255),
	Color(255, 148, 211),
	Color(0, 0, 0),
	Color(19, 19, 19),
	Color(40, 40, 40),
	Color(54, 54, 54),
	Color(77, 77, 77),
	Color(101, 101, 101),
	Color(129, 129, 129),
	Color(159, 159, 159),
	Color(188, 188, 188),
	Color(226, 226, 226),
	Color(255, 255, 255),
}
_M.Colors = COLORS

do -- nearest
	_M.ColorsLAB = {}
	local function RGBToLAB(r, g, b)
		r = (r / 255) ^ 2.4
		g = (g / 255) ^ 2.4
		b = (b / 255) ^ 2.4

		local X = r * 0.4124 + g * 0.3576 + b * 0.1805
		local Y = r * 0.2126 + g * 0.7152 + b * 0.0722
		local Z = r * 0.0193 + g * 0.1192 + b * 0.9505

		X = X / 0.950489
		Z = Z / 1.088840

		local limit = (6 / 29) ^ 3

		if X > limit then
			X = X ^ 1 / 3
		else
			X = X / 3 * (6 / 29) ^ -2 + 4 / 29
		end
		if Y > limit then
			Y = Y ^ 1 / 3
		else
			Y = Y / 3 * (6 / 29) ^ -2 + 4 / 29
		end
		if Z > limit then
			Z = Z ^ 1 / 3
		else
			Z = Z / 3 * (6 / 29) ^ -2 + 4 / 29
		end

		local L = 116 * Y - 16
		local a = 500 * (X - Y)
		local b_ = 200 * (Y - Z)

		return L, a, b_
	end

	for i = 16, 98 do
		local L, a, b = RGBToLAB(_M.Colors[i]:Unpack())
		_M.ColorsLAB[#_M.ColorsLAB + 1] = {L, a, b}
	end

	local k1, k2, k3 = 0.048, 0.014, 0.014

	---@param col Color
	---@return number
	function _M.ToIRC(col)
		local L1, a1, b1 = RGBToLAB(col:Unpack())

		local candidates = {}
		for i, c in ipairs(_M.ColorsLAB) do
			local L2, a2, b2 = unpack(c)

			local dL = L2 - L1
			local C1 = math.sqrt(a1 * a1 + b1 * b1)
			local C2 = math.sqrt(a2 * a2 + b2 * b2)
			local dC = C2 - C1

			local da, db = a2 - a1, b2 - b1
			local dH = math.sqrt(math.max(0, da * da + db * db - dC * dC))

			local SL = 1
			local SC = 1 + k1 * C1
			local SH = 1 + k2 * C1 + k3 * (C1 * C1)

			local fL = dL / SL
			local fC = dC / SC
			local fH = dH / SH

			local d = fL * fL + fC * fC + fH * fH

			candidates[#candidates + 1] = {i, d}
		end
		table.sort(candidates, function(x, y)
			return x[2] < y[2]
		end)

		return candidates[1][1] + 15
	end
end

local PATTERNS = {
	{"\x03%d%d?",        "c"}, -- foreground
	{"\x03%d%d?,%d%d?",  "c"}, -- foreground + background
	{"\x03,%d%d?",       "c"}, -- background only (stripped)
	{"\x04%x%x%x%x%x%x", "h"}, -- hex
	{"\x0f",             "r"}, -- reset
}
function _M.ParseString(str, default)
	if default == nil then default = _M.Colors[0] end

	local out = {}

	-- Strip unsupported
	str:gsub("\x02", "") -- bold
	str:gsub("\x1d", "") -- italic
	str:gsub("\x1f", "") -- underline
	str:gsub("\x1e", "") -- strikethrough
	str:gsub("\x11", "") -- monospace
	str:gsub("\x16", "") -- reverse

	local currentPos = 1
	local len = string.len(str)
	local matched = true

	while currentPos <= len and matched do
		matched = false

		local fMatch, fStart, fEnd

		for _, pattern in ipairs(PATTERNS) do
			local startPos, endPos = string.find(str, pattern[1], currentPos)
			if startPos and (fStart == nil or startPos < fStart) then
				fMatch = pattern
				fStart = startPos
				fEnd = endPos
				matched = true
			end
		end
		if not fStart then break end

		if currentPos < fStart then
			out[#out + 1] = utf8.sub(str, currentPos, fStart - 1)
		end

		local codeStr = utf8.sub(str, fStart, fEnd)
		local fType = fMatch[2]
		if fType == "c" then
			local code = codeStr:match("^\x03(%d+)")
			if code then
				if #code == 2 and code:sub(1, 1) == "0" then
					code = code:sub(2)
				end

				local color = _M.Colors[tonumber(code)]
				if code == "99" or color == nil then
					color = default
				end

				out[#out + 1] = color
			end
		elseif fType == "h" then
			local hex = codeStr:match("^\x04(%x%x%x%x%x%x)")
			if hex then
				out[#out + 1] = HexToColor(hex)
			end
		elseif fType == "r" then
			out[#out + 1] = default
		end

		currentPos = fEnd + 1
	end
	if currentPos <= len then
		out[#out + 1] = utf8.sub(str, currentPos)
	end

	return out
end

return _M
