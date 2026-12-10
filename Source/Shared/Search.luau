--!strict
--!optimize 2

--[[
    Copyright (C) 2026 vantoanvh
    SPDX-License-Identifier: MPL-2.0
]]

--[[
    Purpose:
        Decides whether a completion search key matches a candidate key.

    Invariants:
        - Callers pass lowercase text and search keys.
        - Searches shorter than three characters match nothing unless short searches are allowed.
]]

const function Matches(Text: string, Search: string, AllowShortSearch: boolean?): boolean
	if not AllowShortSearch and #Search < 3 then
		return false
	end

	return string.find(Text, Search, 1, true) ~= nil
end

return Matches
