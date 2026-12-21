import json, os, re, hashlib

ROOT=os.path.dirname(os.path.abspath(__file__))
EXT=os.path.join(ROOT,'extensions')
sites=json.load(open('/tmp/nsfw_sites.json'))

def slugify(s):
    s=s.lower()
    s=re.sub(r'[^a-z0-9]+','_',s).strip('_')
    return s[:50] or 'site'

def domain_key(base):
    d=re.sub(r'^https?://','',base).strip('/')
    d=d.split('/')[0]
    d=d.replace('www.','')
    return d

# sites to skip because they are clearly unusable as simple web scrape (local IPs / dead / need auth-only app flows) - still keep if http/https public
# but avoid duplicates by base
seen_ids=set()

TEMPLATE = r'''-- @id {id}
-- @name {name}
-- @lang {lang}
-- @version 1
-- @nsfw true
-- @baseUrl {base}
--
-- Anikio port for {name}. Original source: yuzono/anime-repo (Aniyomi). NSFW.

local BASE = "{base}"
local p = Parser:new("{name}", BASE, "{lang_code}", "{parser_id}", 1)
local HEADERS = {{ ["Referer"] = BASE .. "/", ["User-Agent"] = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36" }}

local function absUrl(path)
	if type(path) ~= "string" or path == "" then return "" end
	if path:match("^https?://") then return path end
	if path:sub(1, 2) == "//" then return "https:" .. path end
	return BASE .. (path:sub(1, 1) == "/" and path or ("/" .. path))
end
local function decodeEntities(s)
	if type(s) ~= "string" then return s end
	s = s:gsub("&#(%d+);", function(n) local v = tonumber(n) return (v and v > 0 and v < 256) and string.char(v) or "" end)
	return s:gsub("&quot;", '"'):gsub("&amp;", "&"):gsub("&#39;", "'"):gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&nbsp;", " ")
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
	local count, seen = 0, {{}}
	-- WP/anime card pattern
	for block in html:gmatch('<article[^>]-class="[^"]*bs[^"]*"[^>]*>(.-)</article>') do
		local href = block:match('href="([^"]+)"')
		local title = block:match('title="([^"]+)"') or block:match('<h2[^>]*>(.-)</h2>')
		title = decodeEntities(stripTags(title or ""))
		local img = block:match('<img[^>]+data%-src="([^"]+)"') or block:match('<img[^>]+src="([^"]+)"') or ""
		if href and title ~= "" and not seen[href] then
			seen[href] = true
			dt[#dt + 1] = CreateManga(title, absUrl(href), absUrl(img), p.ID, href)
			count = count + 1
		end
	end
	-- generic post/thumb cards
	if count == 0 then
		for href, img, title in html:gmatch('<a[^>]+href="([^"]+)"[^>]*>.-<img[^>]+src="([^"]+)"[^>]*.-</a>') do
			-- try to find title near
		end
		for href, title in html:gmatch('<h%d[^>]*>%s*<a[^>]+href="([^"]+)"[^>]*>(.-)</a>') do
			title = decodeEntities(stripTags(title or ""))
			if href and title ~= "" and not seen[href] and not href:match("^#") then
				seen[href] = true
				dt[#dt+1] = CreateManga(title, absUrl(href), "", p.ID, href)
				count = count + 1
			end
		end
	end
	-- fallback: any link with /anime/ or /series/ or /watch/
	if count == 0 then
		for href, title in html:gmatch('<a[^>]+href="([^"]+/(?:anime|series|hentai|video|watch)/[^"]+)"[^>]*[^>]*>(.-)</a>') do
			title = decodeEntities(stripTags(title or ""))
			if title ~= "" and #title > 2 and not seen[href] then
				seen[href] = true
				dt[#dt+1] = CreateManga(title, absUrl(href), "", p.ID, href)
				count = count + 1
			end
		end
	end
	if count == 0 then dt.NoPages = true end
end

function p:getPopularAnime(page, dt)
	local urls = {{
		BASE .. "/anime/?page=" .. tostring(page) .. "&status=&type=&order=popular",
		BASE .. "/popular/page/" .. tostring(page) .. "/",
		BASE .. "/?page=" .. tostring(page),
	}}
	parseList(getBody(urls[1]), dt)
	if #dt == 0 then dt.NoPages = false; parseList(getBody(urls[2]), dt) end
	if #dt == 0 then dt.NoPages = false; parseList(getBody(urls[3]), dt) end
end

function p:getLatestAnime(page, dt)
	local url = page == 1 and (BASE .. "/") or (BASE .. "/page/" .. tostring(page) .. "/")
	parseList(getBody(url), dt)
end

function p:searchAnime(query, page, dt)
	local q = (Engines and Engines.decodeSearch and Engines.decodeSearch(query)) or (query or "")
	if Http and Http.encode then q = Http.encode(q) end
	parseList(getBody(BASE .. "/page/" .. tostring(page) .. "/?s=" .. q), dt)
	if #dt == 0 then dt.NoPages = false; parseList(getBody(BASE .. "/search?q=" .. q .. "&page=" .. tostring(page)), dt) end
end

function p:getEpisodes(anime, dt)
	local body = getBody(absUrl(anime.Link))
	if body == "" then return end
	local desc = body:match('<meta%s+property="og:description"%s+content="([^"]*)"') or body:match('<div[^>]+class="[^"]*entry%-content[^"]*"[^>]*>(.-)</div>') or ""
	dt.Description = decodeEntities(stripTags(desc))
	local og = body:match('<meta%s+property="og:image"%s+content="([^"]+)"')
	if og and og ~= "" and (anime.ImageLink == nil or anime.ImageLink == "") then anime.ImageLink = absUrl(og) end

	local eps, seen = {{}}, {{}}
	for href, num in body:gmatch('<a[^>]+href="([^"]+episode[^"]*/)"[^>]*>.-<div[^>]+class="epl%-num"[^>]*>%s*([^<]+)%s*</div>') do
		href = absUrl(href)
		if not seen[href] then seen[href]=true eps[#eps+1]={{n=tonumber(num) or #eps+1, link=href}} end
	end
	if #eps == 0 then
		for href in body:gmatch('<a[^>]+href="([^"]*episode[^"]+/)"') do
			href = absUrl(href)
			if not seen[href] then seen[href]=true local n=tonumber(href:match("episode%-([%d%.]+)")) or #eps+1 eps[#eps+1]={{n=n,link=href}} end
		end
	end
	-- if it's a single-video page (no episode list), treat page itself as one episode
	if #eps == 0 then
		dt[#dt+1] = {{ Name = "Watch", Link = absUrl(anime.Link), Manga = anime }}
		return
	end
	table.sort(eps, function(a,b) return a.n < b.n end)
	for _, ep in ipairs(eps) do dt[#dt+1] = {{ Name = "Episode " .. tostring(ep.n), Link = ep.link, Manga = anime }} end
end

function p:getEpisodeStreams(episode, dt)
	local pageUrl = absUrl(episode.Link)
	local body = getBody(pageUrl)
	if body == "" then return end
	local seen = {{}}
	local function add(url, server, fmt)
		if type(url) ~= "string" or url == "" or seen[url] then return end
		seen[url] = true
		if fmt == "hls" or fmt == "mp4" then
			dt[#dt+1] = {{ url=url, quality="Auto", format=fmt, server=server or "Direct", subOrDub="sub", headers={{["Referer"]=pageUrl}} }}
		else
			dt[#dt+1] = {{ embed=url, server=server or "Mirror", subOrDub="sub", headers={{["Referer"]=pageUrl}} }}
		end
	end
	for src in body:gmatch('<iframe[^>]+src="([^"]+)"') do
		src = src:gsub("&amp;","&")
		if src:match("^//") then src="https:"..src end
		if src:match("^https?://") then
			local host = src:match("^https?://([^/]+)") or "Mirror"
			if not host:match("facebook") and not host:match("disqus") and not host:match("google%%.com/recaptcha") then add(src, host, "embed") end
		end
	end
	for src in body:gmatch('<source[^>]+src="([^"]+)"') do
		src = src:gsub("&amp;","&")
		if src:match("%.m3u8") then add(src, "Direct", "hls")
		elseif src:match("%.mp4") then add(src, "Direct", "mp4") end
	end
	for val in body:gmatch('<option[^>]+value="([^"]+)"[^>]*>') do
		if #val > 20 and not val:match("^https?://") and Extractors and Extractors.base64Decode then
			local ok, res = pcall(Extractors.base64Decode, val)
			if ok and type(res) == "string" and res:match("^https?://") then add(res, res:match("^https?://([^/]+)"), "embed") end
		elseif val:match("^https?://") then
			add(val, val:match("^https?://([^/]+)"), "embed")
		end
	end
	for url in body:gmatch('["\'](https?://[^"\']+%.m3u8[^"\']*)["\']') do add(url:gsub("\\/", "/"), "Direct", "hls") end
	for url in body:gmatch('["\'](https?://[^"\']+%.mp4[^"\']*)["\']') do add(url:gsub("\\/", "/"), "Direct", "mp4") end
end

return p
'''

made=0
for s in sites:
    base=s['base']
    dom=domain_key(base)
    # skip local/private IP media servers
    if re.match(r'^(10\.|192\.168\.|172\.(1[6-9]|2|3[01])\.|127\.)', dom): 
        continue
    # skip sites that are clearly not scrapeable generic (big video platforms with heavy anti-bot/API-only) - still generate but name indicates; better include.
    fid = 'anikio.nsfw.' + slugify(dom + '_' + (base.split('/',3)[-1] if base.count('/')>2 else ''))
    # make unique
    base_id = fid
    i=2
    while fid in seen_ids:
        fid = base_id + '_' + str(i); i+=1
    seen_ids.add(fid)
    parser_id = 'ANIKIO_NSFW_' + re.sub(r'[^A-Z0-9]+','_', dom.upper()).strip('_')[:40]
    # ensure unique parser id by suffix
    # filename
    fname = 'nsfw_' + slugify(dom) + '.lua'
    path = os.path.join(EXT, fname)
    if os.path.exists(path):
        # append path part
        extra = slugify(base.split('/',3)[-1]) if base.count('/')>2 else ''
        if extra:
            fname = 'nsfw_' + slugify(dom) + '_' + extra + '.lua'
            path = os.path.join(EXT, fname)
    lang = s['lang']
    # lang_code mapped below
    # but better use Engines mapping by setting lang properly in Parser:new 3rd arg? Parser:new takes (Name,Link,Lang,ID,Version) where Lang is catalog code like ENG.
    # Actually engines use toParserLang; but extensions pass code directly. Use map:
    lang_map={'all':'DIF','en':'ENG','es':'ESP','pt':'PRT','pt-BR':'BRA','fr':'FRA','de':'DEU','it':'ITA','ru':'RUS','id':'IDN','pl':'POL','tr':'TUR','ja':'JAP','zh':'CHN','zh-hk':'CHN','zh-tw':'CHN','ko':'KOR','hi':'HIN','ar':'ARA','th':'THA','vi':'VIE','bn':'BEN','uk':'UKR','ro':'ROU','cs':'CES','hu':'HUN','nl':'NLD','ms':'MSA','fa':'FAS','bg':'BUL','sr':'SRP','fil':'FIL'}
    lang_code = lang_map.get(lang, 'DIF')
    name = s['name']
    # avoid overwriting existing non-nsfw animepahe/aniwaves
    content = TEMPLATE.format(id=fid, name=name.replace('"','\\"'), lang=lang, base=base, lang_code=lang_code, parser_id=parser_id)
    with open(path,'w') as f: f.write(content)
    made+=1
    print('made', fname)
print('TOTAL MADE', made)
