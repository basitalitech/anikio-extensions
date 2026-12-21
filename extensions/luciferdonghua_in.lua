-- @id anikio.luciferdonghua.in
-- @name LuciferDonghua
-- @lang en
-- @version 1
-- @nsfw false
-- @baseUrl https://luciferdonghua.in
--
-- Anikio port for LuciferDonghua. Original source: yuzono/anime-repo (Aniyomi).

local BASE = "https://luciferdonghua.in"
local p = Parser:new("LuciferDonghua", BASE, "ENG", "ANIKIO_LUCIFERDONGHUA_IN", 1)

local HEADERS = { ["Referer"] = BASE .. "/", ["User-Agent"] = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36" }

local function absUrl(path)
	if type(path) ~= "string" or path == "" then return "" end
	if path:match("^https?://") then return path end
	if path:sub(1, 2) == "//" then return "https:" .. path end
	return BASE .. (path:sub(1, 1) == "/" and path or ("/" .. path))
end

local function decodeEntities(s)
	if type(s) ~= "string" then return s end
	s = s:gsub("&#(%d+);", function(n) local v = tonumber(n) return (v and v > 0 and v < 256) and string.char(v) or "" end)
	s = s:gsub("&quot;", '"'):gsub("&amp;", "&"):gsub("&#39;", "'"):gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&nbsp;", " ")
	return s
end

local function stripTags(s)
	if type(s) ~= "string" then return "" end
	s = s:gsub("<br%s*/?>", "\n"):gsub("<[^>]+>", " ")
	s = s:gsub("%s+\n", "\n"):gsub("\n%s+", "\n"):gsub("[ \t]+", " ")
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function getBody(url)
	if not Http or not Http.get then return "" end
	local body = Http.get(url, HEADERS)
	return type(body) == "string" and body or ""
end

local function parseList(html, dt)
	if type(html) ~= "string" or html == "" then dt.NoPages = true return end
	local count, seen = 0, {}
	for block in html:gmatch('<article[^>]-class="[^"]*bs[^"]*"[^>]*>(.-)</article>') do
		local href = block:match('href="([^"]+)"')
		local title = block:match('title="([^"]+)"') or block:match('<h2[^>]*>(.-)</h2>')
		title = decodeEntities(stripTags(title or ""))
		local img = block:match('<img[^>]+data%-src="([^"]+)"') or block:match('<img[^>]+src="([^"]+)"') or ""
		if href and title ~= "" and not seen[href] and not href:match("/episode/") then
			seen[href] = true
			dt[#dt + 1] = CreateManga(title, absUrl(href), absUrl(img), p.ID, href)
			count = count + 1
		end
	end
	if count == 0 then
		for href, title in html:gmatch('<a[^>]+href="([^"]+/anime/[^"]+/)"[^>]*title="([^"]+)"') do
			if not seen[href] then
				seen[href] = true
				dt[#dt + 1] = CreateManga(decodeEntities(title), absUrl(href), "", p.ID, href)
				count = count + 1
			end
		end
	end
	if count == 0 then dt.NoPages = true end
end

function p:getPopularAnime(page, dt)
	parseList(getBody(BASE .. "/anime/?page=" .. tostring(page) .. "&status=&type=&order=popular"), dt)
end

function p:getLatestAnime(page, dt)
	local url = page == 1 and (BASE .. "/") or (BASE .. "/page/" .. tostring(page) .. "/")
	parseList(getBody(url), dt)
end

function p:searchAnime(query, page, dt)
	local q = (Engines and Engines.decodeSearch and Engines.decodeSearch(query)) or (query or "")
	if Http and Http.encode then q = Http.encode(q) end
	parseList(getBody(BASE .. "/page/" .. tostring(page) .. "/?s=" .. q), dt)
end

function p:getEpisodes(anime, dt)
	local body = getBody(absUrl(anime.Link))
	if body == "" then return end
	local desc = body:match('<div[^>]+class="[^"]*entry%-content[^"]*"[^>]*>(.-)</div>%s*<div')
		or body:match('<div[^>]+class="[^"]*synopsis[^"]*"[^>]*>(.-)</div>')
		or body:match('<meta%s+property="og:description"%s+content="([^"]*)"') or ""
	dt.Description = decodeEntities(stripTags(desc))
	local og = body:match('<meta%s+property="og:image"%s+content="([^"]+)"')
	if og and og ~= "" and (anime.ImageLink == nil or anime.ImageLink == "") then anime.ImageLink = absUrl(og) end

	local eps, seen = {}, {}
	for href, num in body:gmatch('<a[^>]+href="([^"]+episode[^"]*/)"[^>]*>.-<div[^>]+class="epl%-num"[^>]*>%s*([^<]+)%s*</div>') do
		href = absUrl(href)
		if not seen[href] then seen[href] = true eps[#eps+1] = { n = tonumber(num) or #eps+1, link = href } end
	end
	if #eps == 0 then
		for href in body:gmatch('<a[^>]+href="([^"]*episode[^"]+/)"') do
			href = absUrl(href)
			if not seen[href] then
				seen[href] = true
				local n = tonumber(href:match("episode%-([%d%.]+)")) or #eps + 1
				eps[#eps+1] = { n = n, link = href }
			end
		end
	end
	table.sort(eps, function(a,b) return a.n < b.n end)
	for _, ep in ipairs(eps) do dt[#dt+1] = { Name = "Episode " .. tostring(ep.n), Link = ep.link, Manga = anime } end
end

function p:getEpisodeStreams(episode, dt)
	local pageUrl = absUrl(episode.Link)
	local body = getBody(pageUrl)
	if body == "" then return end
	local seen = {}
	local function add(url, server, fmt)
		if type(url) ~= "string" or url == "" or seen[url] then return end
		seen[url] = true
		if fmt == "hls" or fmt == "mp4" then
			dt[#dt+1] = { url = url, quality = "Auto", format = fmt, server = server or "Direct", subOrDub = "sub", headers = { ["Referer"] = pageUrl } }
		else
			dt[#dt+1] = { embed = url, server = server or "Mirror", subOrDub = "sub", headers = { ["Referer"] = pageUrl } }
		end
	end
	for src in body:gmatch('<iframe[^>]+src="([^"]+)"') do
		src = src:gsub("&amp;", "&")
		if src:match("^//") then src = "https:" .. src end
		if src:match("^https?://") then
			local host = src:match("^https?://([^/]+)") or "Mirror"
			if not host:match("facebook") and not host:match("disqus") and not host:match("google%%.com/recaptcha") then
				add(src, host, "embed")
			end
		end
	end
	for val in body:gmatch('<option[^>]+value="([^"]+)"[^>]*>') do
		if #val > 20 and not val:match("^https?://") and Extractors and Extractors.base64Decode then
			local ok, res = pcall(Extractors.base64Decode, val)
			if ok and type(res) == "string" and res:match("^https?://") then add(res, res:match("^https?://([^/]+)"), "embed") end
		elseif val:match("^https?://") then
			add(val, val:match("^https?://([^/]+)"), "embed")
		end
	end
	for url in body:gmatch('["\'](https?://[^"\']+%%.m3u8[^"\']*)["\']' ) do add(url:gsub("\\/", "/"), "Direct", "hls") end
	for url in body:gmatch('["\'](https?://[^"\']+%%.mp4[^"\']*)["\']' ) do add(url:gsub("\\/", "/"), "Direct", "mp4") end
end

return p
