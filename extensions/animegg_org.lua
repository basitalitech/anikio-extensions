-- @id anikio.animegg.org
-- @name AnimeGG
-- @lang en
-- @version 1
-- @nsfw false
-- @baseUrl https://www.animegg.org
--
-- Anikio port for AnimeGG. Original source: yuzono/anime-repo (Aniyomi).

local BASE = "https://www.animegg.org"
local p = Parser:new("AnimeGG", BASE, "ENG", "ANIKIO_ANIMEGG_ORG", 1)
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
	return s:gsub("&amp;","&"):gsub("&quot;",'"'):gsub("&#39;","'"):gsub("&lt;","<"):gsub("&gt;",">"):gsub("&nbsp;"," ")
end
local function stripTags(s) if type(s) ~= "string" then return "" end s = s:gsub("<[^>]+>", " "):gsub("%s+", " ") return (s:gsub("^%s+",""):gsub("%s+$","")) end
local function getBody(url) if not Http or not Http.get then return "" end local b = Http.get(url, HEADERS) return type(b)=="string" and b or "" end

local function parseList(html, dt)
	if type(html) ~= "string" or html == "" then dt.NoPages = true return end
	local count, seen = 0, {}
	for href, title in html:gmatch('<a[^>]+href="(/series/[^"]+)"[^>]*>(.-)</a>') do
		if not href:match("/latest%-episode") and not seen[href] then
			title = decodeEntities(stripTags(title))
			if title ~= "" then
				seen[href] = true
				dt[#dt+1] = CreateManga(title, href, "", p.ID, href)
				count = count + 1
			end
		end
	end
	if count == 0 then dt.NoPages = true end
end

function p:getPopularAnime(page, dt)
	if page > 1 then dt.NoPages = true return end
	parseList(getBody(BASE .. "/popular-series"), dt)
end
function p:getLatestAnime(page, dt)
	if page > 1 then dt.NoPages = true return end
	parseList(getBody(BASE .. "/"), dt)
end
function p:searchAnime(query, page, dt)
	if page > 1 then dt.NoPages = true return end
	local q = (Engines and Engines.decodeSearch and Engines.decodeSearch(query)) or (query or "")
	if Http and Http.encode then q = Http.encode(q) end
	parseList(getBody(BASE .. "/search/?q=" .. q), dt)
end

function p:getEpisodes(anime, dt)
	local body = getBody(absUrl(anime.Link))
	if body == "" then return end
	local desc = body:match('<meta%s+name="description"%s+content="([^"]*)"') or body:match('<p[^>]*class="[^"]*description[^"]*"[^>]*>(.-)</p>') or ""
	dt.Description = decodeEntities(stripTags(desc))
	local og = body:match('<meta%s+property="og:image"%s+content="([^"]+)"')
	if og and og ~= "" and (anime.ImageLink == nil or anime.ImageLink == "") then anime.ImageLink = absUrl(og) end

	local eps, seen = {}, {}
	-- episode links often /series/<slug>#episodes?ep=N or /<slug>-episode-N
	for href, label in body:gmatch('<a[^>]+href="([^"]+)"[^>]*>([^<]*[Ee]pisode[^<]*)</a>') do
		if not seen[href] then
			seen[href] = true
			local n = tonumber(label:match("(%d+)")) or tonumber(href:match("ep[=%-](%d+)")) or #eps + 1
			eps[#eps+1] = { n = n, link = href, name = decodeEntities(stripTags(label)) }
		end
	end
	if #eps == 0 then
		for href in body:gmatch('href="([^"]*episode[^"]*)"') do
			if not seen[href] then
				seen[href] = true
				local n = tonumber(href:match("(%d+)")) or #eps + 1
				eps[#eps+1] = { n = n, link = href, name = "Episode " .. n }
			end
		end
	end
	table.sort(eps, function(a,b) return a.n < b.n end)
	for _, ep in ipairs(eps) do
		local name = (ep.name and ep.name ~= "") and ep.name or ("Episode " .. tostring(ep.n))
		dt[#dt+1] = { Name = name, Link = absUrl(ep.link), Manga = anime }
	end
end

function p:getEpisodeStreams(episode, dt)
	local pageUrl = absUrl(episode.Link)
	local body = getBody(pageUrl)
	if body == "" then return end
	local seen = {}
	for src in body:gmatch('<iframe[^>]+src="([^"]+)"') do
		src = src:gsub("&amp;","&")
		if src:match("^//") then src = "https:" .. src end
		if src:match("^https?://") and not seen[src] then
			seen[src] = true
			dt[#dt+1] = { embed = src, server = src:match("^https?://([^/]+)") or "Mirror", subOrDub = "sub", headers = { ["Referer"] = pageUrl } }
		end
	end
	for url in body:gmatch('["\'](https?://[^"\']+%.m3u8[^"\']*)["\']') do
		url = url:gsub("\\/", "/")
		if not seen[url] then seen[url]=true dt[#dt+1] = { url=url, quality="Auto", format="hls", server="Direct", subOrDub="sub", headers={["Referer"]=pageUrl} } end
	end
	for url in body:gmatch('["\'](https?://[^"\']+%.mp4[^"\']*)["\']') do
		url = url:gsub("\\/", "/")
		if not seen[url] then seen[url]=true dt[#dt+1] = { url=url, quality="MP4", format="mp4", server="Direct", subOrDub="sub", headers={["Referer"]=pageUrl} } end
	end
end

return p
