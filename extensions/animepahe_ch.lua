-- @id anikio.animepahe.ch
-- @name Animepahe
-- @lang en
-- @version 1
-- @nsfw false
-- @baseUrl https://animepahe.ch
--
-- Manual extension for https://animepahe.ch/
-- Copy to ux0:data/anikio/extensions/manual/animepahe_ch.lua

local BASE = "https://animepahe.ch"
local p = Parser:new("Animepahe", BASE, "ENG", "ANIKIO_ANIMEPAHE_CH", 1)

local HEADERS = { ["Referer"] = BASE .. "/", ["User-Agent"] = "Mozilla/5.0 (Windows NT 10.0; Win64; x64)" }
local BLOG_HEADERS = {
	["Referer"] = "https://www.blogger.com/",
	["User-Agent"] = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36"
}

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
	s = s:gsub("&quot;", '"'):gsub("&amp;", "&"):gsub("&#39;", "'")
	s = s:gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&nbsp;", " ")
	return s
end

local function stripTags(s)
	if type(s) ~= "string" then return "" end
	s = s:gsub("<[^>]+>", " "):gsub("%s+", " ")
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function getBody(url, headers)
	if not Http or not Http.get then return "" end
	-- Do not wrap Http.get in pcall: it yields while the engine runs the request.
	local body = Http.get(url, headers or HEADERS)
	return type(body) == "string" and body or ""
end

local function addSeries(article, dt, seen)
	local href, title = article:match('<a[^>]+href="(https://animepahe%.ch/series/[^"]+/)"[^>]*title="([^"]+)"')
	if not href then
		href, title = article:match('<a[^>]+href="(https://animepahe%.ch/series/[^"]+/)"[^>]*>(.-)</a>')
		title = stripTags(title)
	end
	if not href or seen[href] then return false end
	seen[href] = true
	local cover = article:match('<img[^>]+src="([^"]+)"') or ""
	title = decodeEntities(title):gsub("^%s+", ""):gsub("%s+$", "")
	if title == "" then return false end
	dt[#dt + 1] = CreateManga(title, href, absUrl(cover), p.ID, href:match("/series/([^/]+)/") or href)
	return true
end

local function parseSeriesList(html, dt)
	if type(html) ~= "string" or html == "" then
		dt.NoPages = true
		return
	end
	local count, seen = 0, {}
	for article in html:gmatch('<article[^>]*>(.-)</article>') do
		if addSeries(article, dt, seen) then count = count + 1 end
	end
	-- Series pages show 30 cards; search can show fewer.
	if count == 0 or count < 30 then dt.NoPages = true end
end

local function fetchList(url, dt)
	parseSeriesList(getBody(url), dt)
end

function p:getPopularAnime(page, dt)
	fetchList(BASE .. "/series?page=" .. tostring(page) .. "&status=&type=&order=popular", dt)
end

function p:getLatestAnime(page, dt)
	fetchList(BASE .. "/series?page=" .. tostring(page) .. "&status=&type=&order=update", dt)
end

function p:searchAnime(query, page, dt)
	local q = (Engines and Engines.decodeSearch and Engines.decodeSearch(query)) or (query or "")
	if Http and Http.encode then q = Http.encode(q) end
	fetchList(BASE .. "/?s=" .. q .. "&page=" .. tostring(page), dt)
end

function p:getEpisodes(anime, dt)
	local body = getBody(absUrl(anime.Link))
	if body == "" then return end

	local desc = body:match('<meta%s+name="description"%s+content="([^"]*)"')
		or body:match('<meta%s+property="og:description"%s+content="([^"]*)"')
	if not desc or desc == "" then
		desc = body:match('<div class="entry%-content[^"]*">.-<p>(.-)</p>') or ""
	end
	dt.Description = decodeEntities(stripTags(desc))

	local og = body:match('<meta%s+property="og:image"%s+content="([^"]+)"')
	if og and og ~= "" and (anime.ImageLink == nil or anime.ImageLink == "") then
		anime.ImageLink = absUrl(og)
	end

	local eps, seen = {}, {}
	-- Series pages list episodes newest first inside .eplister; collect and reorder oldest first.
	for href, inner in body:gmatch('<a[^>]+href="(https://animepahe%.ch/[^"]+episode[^"]+/)"[^>]*>(.-)</a>') do
		local num = inner:match('class="epl%-num"[^>]*>%s*(%d+)%s*<')
		if num and not seen[href] then
			seen[href] = true
			eps[#eps + 1] = { n = tonumber(num) or 0, link = href }
		end
	end
	table.sort(eps, function(a, b) return a.n < b.n end)
	for _, ep in ipairs(eps) do
		dt[#dt + 1] = {
			Name = "Episode " .. tostring(ep.n),
			Link = ep.link,
			DurationMs = 1440000,
			Manga = anime
		}
	end
end

local function unescapeBlogger(s)
	if type(s) ~= "string" then return s end
	s = s:gsub("\\u003d", "="):gsub("\\u0026", "&"):gsub("\\u0025", "%")
	s = s:gsub("\\/", "/"):gsub("&quot;", '"'):gsub("&amp;", "&")
	return s
end

local function collectGoogleVideo(html, out, seen)
	if type(html) ~= "string" then return end
	local from = 1
	while true do
		local rel = html:find("googlevideo%.com/videoplayback%?", from)
		if not rel then break end
		from = rel + 1
		local start = html:sub(1, rel):match(".*()https://") or rel
		local stop = html:find("&quot;", start, true)
		if not stop then stop = html:find('"', start, true) end
		if not stop then stop = math.min(#html, start + 2000) end
		local url = unescapeBlogger(html:sub(start, stop - 1))
		if url:match("^https://") and not seen[url] then
			seen[url] = true
			out[#out + 1] = url
		end
	end
end

function p:getEpisodeStreams(episode, dt)
	local pageUrl = absUrl(episode.Link)
	local body = getBody(pageUrl)
	if body == "" then return end

	local subOrDub = "sub"
	local pageTitle = body:match("<title>([^<]+)</title>")
	if pageTitle and pageTitle:lower():find("dub", 1, true) then subOrDub = "dub" end

	-- Animepahe episode pages embed a Blogger player. Its page contains signed
	-- googlevideo MP4 URLs (itag 18 = 360p, itag 22 = 720p).
	local embed = body:match('<iframe[^>]+src="(https://www%.blogger%.com/video%.g%?[^"]+)"')
	if not embed then return end
	embed = unescapeBlogger(embed)
	local player = getBody(embed, BLOG_HEADERS)
	if player == "" then return end

	local urls, seen, qualities = {}, {}, {}
	collectGoogleVideo(player, urls, seen)
	for _, url in ipairs(urls) do
		local itag = url:match("[?&]itag=(%d+)")
		local quality = nil
		if itag == "22" then quality = "720p"
		elseif itag == "18" then quality = "360p" end
		if quality and not qualities[quality] then
			qualities[quality] = true
			dt[#dt + 1] = {
				url = url,
				quality = quality,
				format = "mp4",
				server = "Blogger",
				subOrDub = subOrDub,
				headers = BLOG_HEADERS
			}
		end
	end
end

return p
