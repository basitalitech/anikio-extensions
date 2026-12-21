-- @id anikio.aniwaves.pro
-- @name Aniwaves
-- @lang en
-- @version 1
-- @nsfw false
-- @baseUrl https://aniwaves.pro
--
-- Manual extension for https://aniwaves.pro/
-- Copy to ux0:data/anikio/extensions/manual/aniwaves_pro.lua

local BASE = "https://aniwaves.pro"
local p = Parser:new("Aniwaves", BASE, "ENG", "ANIKIO_ANIWAVES_PRO", 1)

local HEADERS = { ["Referer"] = BASE .. "/", ["User-Agent"] = "Mozilla/5.0 (Windows NT 10.0; Win64; x64)" }

local function absUrl(path)
	if type(path) ~= "string" or path == "" then return "" end
	if path:match("^https?://") then return path end
	if path:sub(1, 2) == "//" then return "https:" .. path end
	return BASE .. (path:sub(1, 1) == "/" and path or ("/" .. path))
end

local function decodeEntities(s)
	if type(s) ~= "string" then return s end
	s = s:gsub("&#(%d+);", function(n)
		local v = tonumber(n)
		return (v and v > 0 and v < 256) and string.char(v) or ""
	end)
	s = s:gsub("&amp;", "&"):gsub("&quot;", '"'):gsub("&#39;", "'")
	s = s:gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&nbsp;", " ")
	return s
end

local function stripTags(s)
	if type(s) ~= "string" then return "" end
	s = s:gsub("<[^>]+>", " "):gsub("%s+", " ")
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function getBody(url)
	if not Http or not Http.get then return "" end
	-- Do not wrap Http.get in pcall: it yields while the engine runs the request.
	local body = Http.get(url, HEADERS)
	return type(body) == "string" and body or ""
end

local function parseList(html, dt)
	if type(html) ~= "string" or html == "" then
		dt.NoPages = true
		return
	end
	local count = 0
	local seen = {}
	-- Aniwaves SSR cards: <a href="/watch/12345-slug"> ... <img alt="Title" src="/media/..."> ... </a>
	for href, block in html:gmatch('<a[^>]+href="(/watch/%d+%-?[^"]*)"[^>]*>(.-)</a>') do
		local path = href:match("(/watch/[%d]+%-[^/?#]+)")
		if path and not seen[path] then
			seen[path] = true
			local cover = block:match('<img[^>]+src="([^"]+)"') or ""
			local title = block:match('<img[^>]+alt="([^"]+)"') or ""
			if title == "" then
				title = block:match("%-%-%-t=[^%-]+%-%->([^%<]+)<!%-%-%-") or stripTags(block)
			end
			title = decodeEntities(title):gsub("^%s+", ""):gsub("%s+$", "")
			if title ~= "" then
				dt[#dt + 1] = CreateManga(title, path, absUrl(cover), p.ID, path)
				count = count + 1
			end
		end
	end
	-- Browse/search pages paginate but the last page can contain a few results only;
	-- an empty page is the reliable end marker.
	if count == 0 then dt.NoPages = true end
end

local function fetchList(url, dt)
	parseList(getBody(url), dt)
end

function p:getPopularAnime(page, dt)
	fetchList(BASE .. "/browse/popular?page=" .. tostring(page), dt)
end

function p:getLatestAnime(page, dt)
	fetchList(BASE .. "/browse/new?page=" .. tostring(page), dt)
end

function p:searchAnime(query, page, dt)
	local q = (Engines and Engines.decodeSearch and Engines.decodeSearch(query)) or (query or "")
	if Http and Http.encode then q = Http.encode(q) end
	fetchList(BASE .. "/search?word=" .. q .. "&page=" .. tostring(page), dt)
end

local function addEpisode(eps, link, name, seen)
	if seen[link] then return end
	seen[link] = true
	local n = tonumber(name:match("(%d+)")) or (#eps + 1)
	eps[#eps + 1] = { n = n, link = link, name = "Episode " .. tostring(n) }
end

local function parseEpisodes(body, anime, dt)
	if type(body) ~= "string" or body == "" then return end
	local eps, seen = {}, {}
	-- Episode anchors: <a href="/watch/<id>-<slug>/ep-<epid>">1</a>
	for path, inner in body:gmatch('<a[^>]+href="(/watch/[^"]+/ep%-[^"]+)"[^>]*>(.-)</a>') do
		addEpisode(eps, path, stripTags(inner), seen)
	end
	-- Fallback for episode links with looser (unquoted / single-quoted) hrefs
	if #eps == 0 then
		for path in body:gmatch('(/watch/[^%s"\'<>]+/ep%-[%w%-]+)') do
			local num = path:match("ep%-(%d+)") or tostring(#eps + 1)
			addEpisode(eps, path, num, seen)
		end
	end
	table.sort(eps, function(a, b)
		if a.n ~= b.n then return a.n < b.n end
		return a.link < b.link
	end)
	for _, ep in ipairs(eps) do
		dt[#dt + 1] = { Name = ep.name, Link = ep.link, Manga = anime }
	end
end

function p:getEpisodes(anime, dt)
	local body = getBody(absUrl(anime.Link))
	if body == "" then return end

	local desc = body:match('<meta%s+name="description"%s+content="([^"]*)"')
		or body:match('<meta%s+property="og:description"%s+content="([^"]*)"')
	dt.Description = decodeEntities(desc or "")

	local og = body:match('<meta%s+property="og:image"%s+content="([^"]+)"')
	if og and og ~= "" and (anime.ImageLink == nil or anime.ImageLink == "") then
		anime.ImageLink = absUrl(og)
	end

	parseEpisodes(body, anime, dt)
end

local function unescapeJs(s)
	if type(s) ~= "string" then return s end
	s = s:gsub("\\u003d", "="):gsub("\\u0026", "&"):gsub("\\/", "/")
	return s
end

local function captionUrls(body)
	local urls, seen = {}, {}
	for u in body:gmatch('https://[^"]+%.vtt[^"]*') do
		u = unescapeJs(u)
		if not seen[u] then
			seen[u] = true
			urls[#urls + 1] = { label = "English", lang = "en", url = u, format = "vtt" }
		end
	end
	return urls
end

local function addM3u8Streams(body, pageUrl, dt, subs)
	if type(body) ~= "string" then return end
	local seen = {}
	for mStart, rawUrl in body:gmatch('()"(https://[^"]+%.m3u8[^"]*)"') do
		local url = unescapeJs(rawUrl)
		if not seen[url] and url:match("^https://") then
			seen[url] = true
			local ctx = body:sub(math.max(1, mStart - 300), mStart)
			local subOrDub, server = "sub", "Aniwaves"
			-- Qwik SSR stores source rows as ...,"dub","Vidplay","https://...m3u8"...
			-- Pick the closest sub/dub marker before this URL and the token after it.
			local dubPos = ctx:match('.*(),"dub"')
			local subPos = ctx:match('.*(),"sub"')
			if dubPos and (not subPos or dubPos > subPos) then
				subOrDub = "dub"
				server = ctx:sub(dubPos):match('^,"dub","([^"]+)"') or server
			elseif subPos then
				subOrDub = "sub"
				server = ctx:sub(subPos):match('^,"sub","([^"]+)"') or server
			end
			if server == "1" then server = "Server 1" end
			if server == url or server:match("^https?://") or server:match("^%d+$") then
				server = "Aniwaves"
			end
			local quality = "Auto"
			if url:match("1080") then quality = "1080p"
			elseif url:match("720") then quality = "720p"
			elseif url:match("480") then quality = "480p" end

			dt[#dt + 1] = {
				url = url,
				quality = quality,
				format = "hls",
				server = server,
				subOrDub = subOrDub,
				headers = { ["Referer"] = pageUrl, ["Origin"] = BASE },
				subtitles = (subOrDub == "sub") and subs or {}
			}
		end
	end
end

function p:getEpisodeStreams(episode, dt)
	local pageUrl = absUrl(episode.Link)
	local body = getBody(pageUrl)
	if body == "" then return end
	local subs = captionUrls(body)
	addM3u8Streams(body, pageUrl, dt, subs)
	-- Some SSR payloads escape the slashes differently
	if #dt == 0 then
		addM3u8Streams(body:gsub("\\/", "/"), pageUrl, dt, subs)
	end
end

return p
