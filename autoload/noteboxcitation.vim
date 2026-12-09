vim9script

# Pandoc atiflari: imlecteki @key'nin bibfile girdisini popup'ta gosterir
# ve file/url hedefini acar.  Ortak bibfile cozumleyicisi notebox.vim'dedir.

import autoload 'notebox.vim'

const KEY_PAT = '@\zs[A-Za-z0-9_:.#$%&+?<>~/-]\+'

const TEXT_EXT = ['md', 'markdown', 'vim', 'txt', 'py', 'sh', 'bash',
	'zsh', 'bib', 'yaml', 'yml', 'json', 'toml', 'c', 'h', 'cpp',
	'hpp', 'cc', 'css', 'js', 'ts', 'html', 'lua', 'conf', 'ini', 'tex']

var bib_cache: dict<any> = {}
var popup_id: number = 0
var popup_key: string = ''
var popup_buf: number = 0


def IsSpace(c: string): bool
	return c == ' ' || c == "\t" || c == "\n" || c == "\r"
enddef


def CharAt(text: string, pos: number): string
	return strpart(text, pos, 1)
enddef


def IsUrl(value: string): bool
	return value =~? '^[a-z][a-z0-9+.-]*://' || value =~? '^mailto:'
enddef


def IsTextFile(path: string): bool
	var ext = tolower(fnamemodify(path, ':e'))
	if ext == ''
		return true
	endif
	return index(TEXT_EXT, ext) >= 0
enddef


# Imlecteki atif anahtari.  @email ve \@ gibi durumlar atlanir.
export def KeyAtCursor(): string
	var line = getline('.')
	if stridx(line, '@') < 0
		return ''
	endif
	if has('syntax') && exists('g:syntax_on')
		var syn = synIDattr(synID(line('.'), col('.'), 1), 'name')
		if syn =~# 'markdownCode'
			return ''
		endif
	endif
	var col = col('.') - 1
	var start = 0
	while true
		var m = matchstrpos(line, KEY_PAT, start)
		if m[1] < 0
			break
		endif
		var s: number = m[1]
		var e: number = m[2]
		var ok = true
		if s > 1
			var prev = strpart(line, s - 2, 1)
			if prev == '\' || prev =~# '[A-Za-z0-9_]'
				ok = false
			endif
		endif
		if ok && col >= s - 1 && col < e
			return m[0]
		endif
		start = e
	endwhile
	return ''
enddef


def ParseFields(lines: list<string>): dict<string>
	var text = join(lines, "\n")
	var fields: dict<string> = {}
	var comma = stridx(text, ',')
	if comma < 0
		return fields
	endif
	var pos = comma + 1
	while pos < len(text)
		while pos < len(text) && (IsSpace(CharAt(text, pos)) || CharAt(text, pos) == ',')
			pos += 1
		endwhile
		if pos >= len(text)
			break
		endif
		var c = CharAt(text, pos)
		if c == '}' || c == ')'
			break
		endif
		var nm = matchstrpos(text, '\v[A-Za-z][A-Za-z0-9_-]*', pos)
		if nm[1] < 0
			break
		endif
		var name = tolower(nm[0])
		pos = nm[2]
		while pos < len(text) && IsSpace(CharAt(text, pos))
			pos += 1
		endwhile
		if pos >= len(text) || CharAt(text, pos) != '='
			var nc = stridx(text, ',', pos)
			if nc < 0
				break
			endif
			pos = nc + 1
			continue
		endif
		pos += 1
		while pos < len(text) && IsSpace(CharAt(text, pos))
			pos += 1
		endwhile
		if pos >= len(text)
			break
		endif
		var value = ''
		c = CharAt(text, pos)
		if c == '{'
			var depth = 0
			var vstart = pos + 1
			while pos < len(text)
				var ch = CharAt(text, pos)
				if ch == '\'
					pos += 2
					continue
				endif
				if ch == '{'
					depth += 1
				elseif ch == '}'
					depth -= 1
					if depth == 0
						value = strpart(text, vstart, pos - vstart)
						pos += 1
						break
					endif
				endif
				pos += 1
			endwhile
		elseif c == '"'
			pos += 1
			var vstart = pos
			while pos < len(text)
				var ch = CharAt(text, pos)
				if ch == '\'
					pos += 2
					continue
				endif
				if ch == '"'
					value = strpart(text, vstart, pos - vstart)
					pos += 1
					break
				endif
				pos += 1
			endwhile
		else
			var vstart = pos
			while pos < len(text)
				var ch = CharAt(text, pos)
				if ch == ',' || ch == "\n" || ch == '}'
					break
				endif
				pos += 1
			endwhile
			value = strpart(text, vstart, pos - vstart)
		endif
		fields[name] = trim(value)
	endwhile
	return fields
enddef


def ParseEntries(path: string): dict<any>
	var entries: dict<any> = {}
	if !filereadable(path)
		return entries
	endif
	var lines = readfile(path)
	var i = 0
	while i < len(lines)
		var line = lines[i]
		var m = matchlist(line, '^\s*@\(\w\+\)\s*[{(]\s*\([^,]*\),')
		if empty(m)
			i += 1
			continue
		endif
		var typ = tolower(m[1])
		var section = lines[i]
		var opener = '{'
		var closer = '}'
		if section =~ '^\s*@\w\+\s*('
			opener = '('
			closer = ')'
		endif
		var start = i
		var depth = 0
		var started = false
		while i < len(lines)
			var text = lines[i]
			var j = 0
			while j < len(text)
				var c = CharAt(text, j)
				if c == '\'
					j += 2
					continue
				endif
				if c == opener
					depth += 1
					started = true
				elseif c == closer
					depth -= 1
				endif
				j += 1
			endwhile
			if started && depth <= 0
				break
			endif
			i += 1
		endwhile
		var raw = lines[start : (i < len(lines) ? i : len(lines) - 1)]
		var entry_key = trim(m[2])
		if index(['comment', 'string', 'preamble'], typ) < 0 && entry_key != ''
			if !has_key(entries, entry_key)
				entries[entry_key] = {
					key: entry_key,
					type: m[1],
					lines: raw,
					fields: ParseFields(raw),
					bibfile: path,
				}
			endif
		endif
		i += 1
	endwhile
	return entries
enddef


def CacheFor(path: string): dict<any>
	var full = simplify(fnamemodify(expand(path), ':p'))
	var mtime = getftime(full)
	var size = getfsize(full)
	var cached = get(bib_cache, full, {})
	if !empty(cached) && get(cached, 'mtime', -2) == mtime
		&& get(cached, 'size', -2) == size
		return cached
	endif
	var data = {mtime: mtime, size: size, entries: ParseEntries(full)}
	bib_cache[full] = data
	return data
enddef


export def BibFiles(): list<string>
	return notebox.NoteBibFiles()
enddef


export def EntriesFor(key: string): list<dict<any>>
	var clean = trim(key)
	clean = substitute(clean, '^@', '', '')
	if clean == ''
		return []
	endif
	var out: list<dict<any>> = []
	for bibfile in BibFiles()
		var entries: dict<any> = get(CacheFor(bibfile), 'entries', {})
		var found: dict<any> = get(entries, clean, {})
		var variant = clean
		if empty(found)
			while variant =~ '[.,;:!?]$'
				variant = substitute(variant, '[.,;:!?]$', '', '')
				found = get(entries, variant, {})
				if !empty(found)
					break
				endif
			endwhile
		endif
		if empty(found)
			for [ekey, eval] in items(entries)
				if ekey ==? clean || ekey ==? variant
					found = eval
					break
				endif
			endfor
		endif
		if !empty(found)
			out->add(found)
		endif
	endfor
	return out
enddef


export def EntryAtCursor(key: string = ''): dict<any>
	var k = key == '' ? KeyAtCursor() : key
	if k == ''
		return {}
	endif
	var entries = EntriesFor(k)
	return empty(entries) ? {} : entries[0]
enddef


# Zotero/Better BibTeX file alanini temizler.  Ayrica storage:onekini ve
# Windows ayiricilarini destekler.
def FileValues(value: string): list<string>
	var out: list<string> = []
	var whole = trim(value, " \"'")
	if whole =~? '^file://' && whole !~ ';'
		return [substitute(whole, '^file://', '', '')]
	endif
	if IsUrl(whole)
		return [whole]
	endif
	for item in split(value, ';')
		var t = trim(item, " \"'")
		if t == ''
			continue
		endif
		if t =~? '^file://'
			t = substitute(t, '^file://', '', '')
		elseif IsUrl(t)
			out->add(t)
			continue
		endif
		if t =~? '^storage:'
			var rest = substitute(t, '^storage:', '', '')
			var fn = matchstr(rest, '\v[^:]+')
			if fn != ''
				out->add('storage/' .. fn)
				out->add(fn)
			endif
			continue
		endif
		if t =~ '^\a:[\\/]'
			out->add(t)
			continue
		endif
		var m = matchstr(t, '\v[^:]+\.\w+')
		out->add(m == '' ? t : m)
	endfor
	return out
enddef


def CleanUrl(value: string): string
	var v = trim(value)
	var m = matchlist(v, '\\url{\(.\{-}\)}')
	if !empty(m)
		return trim(m[1])
	endif
	m = matchlist(v, '\\href{\(.\{-}\)}')
	if !empty(m)
		return trim(m[1])
	endif
	return v
enddef


def ResolveFileTarget(value: string, bibfile: string): string
	var t = trim(value, " \"'")
	if t == ''
		return ''
	endif
	if t =~ '^\~' || t =~ '^\$'
		return simplify(expand(t))
	endif
	if t =~ '^/' || t =~ '^\a:[\\/]'
		return simplify(expand(t))
	endif
	var bases: list<string> = []
	var note_dir = expand('%:p:h')
	if note_dir != ''
		bases->add(note_dir)
	endif
	var bibdir = fnamemodify(bibfile, ':h')
	if bibdir != '' && bibdir != '.'
		bases->add(bibdir)
	endif
	var box = expand(get(g:, 'notes_directory', ''))
	if box != ''
		bases->add(box)
	endif
	var cwd = getcwd()
	if cwd != ''
		bases->add(cwd)
	endif
	for base in bases
		var cand = simplify(base .. '/' .. t)
		if filereadable(cand) || isdirectory(cand)
			return cand
		endif
	endfor
	if t =~ '\\'
		var alt = substitute(t, '\\', '/', 'g')
		for base in bases
			var cand = simplify(base .. '/' .. alt)
			if filereadable(cand) || isdirectory(cand)
				return cand
			endif
		endfor
	endif
	return empty(bases) ? t : simplify(bases[0] .. '/' .. t)
enddef


# Bib girdisindeki hedefler: file -> url -> doi -> diger alanlardaki URL.
export def TargetsFor(entry: dict<any>): list<dict<any>>
	var targets: list<dict<any>> = []
	if empty(entry)
		return targets
	endif
	var fields: dict<string> = get(entry, 'fields', {})
	var bibfile: string = get(entry, 'bibfile', '')
	for value in FileValues(get(fields, 'file', ''))
		if IsUrl(value)
			targets->add({kind: 'url', value: value})
			continue
		endif
		var path = ResolveFileTarget(value, bibfile)
		if path != ''
			targets->add({
				kind: 'file',
				value: path,
				exists: filereadable(path) || isdirectory(path),
			})
		endif
	endfor
	var url = CleanUrl(get(fields, 'url', ''))
	if url != ''
		targets->add({kind: 'url', value: url})
	endif
	var doi = trim(get(fields, 'doi', ''))
	if doi != ''
		doi = substitute(doi, '^doi:\s*', '', '')
		targets->add({kind: 'url', value: 'https://doi.org/' .. doi})
	endif
	for [name, value] in items(fields)
		if index(['file', 'url', 'doi'], name) >= 0
			continue
		endif
		var m = matchstr(value, 'https\?://[^ \t}]*')
		if m != ''
			targets->add({kind: 'url', value: m})
		endif
	endfor
	var seen: dict<bool> = {}
	var deduped: list<dict<any>> = []
	for t in targets
		var k = t.kind .. ':' .. t.value
		if !has_key(seen, k)
			seen[k] = true
			deduped->add(t)
		endif
	endfor
	var existing: list<dict<any>> = []
	for t in deduped
		if t.kind == 'url' || get(t, 'exists', false)
			existing->add(t)
		endif
	endfor
	return empty(existing) ? deduped : existing
enddef


def BestEntry(entries: list<dict<any>>): dict<any>
	if empty(entries)
		return {}
	endif
	for e in entries
		if !empty(TargetsFor(e))
			return e
		endif
	endfor
	return entries[0]
enddef


def OpenCommand(): any
	var cmd: any = get(g:, 'notebox_citation_open_command', '')
	if empty(cmd)
		cmd = get(g:, 'bibtexcite_openfilecommand', '')
	endif
	if empty(cmd)
		cmd = get(g:, 'notelinks_open_command', 'xdg-open')
	endif
	return cmd
enddef


def OpenExternal(target: string)
	var cmd = OpenCommand()
	var argv: list<string> = []
	if type(cmd) == v:t_list
		argv = copy(cmd)
	else
		argv = [cmd]
	endif
	if empty(argv) || !executable(argv[0])
		echom 'Citation: opener not found: ' .. string(argv)
		return
	endif
	argv->add(target)
	try
		job_start(argv)
	catch
		echom 'Citation: could not open: ' .. target
	endtry
enddef


def OpenTarget(target: dict<any>)
	var value: string = get(target, 'value', '')
	if value == ''
		return
	endif
	if get(target, 'kind', '') == 'url'
		OpenExternal(value)
		return
	endif
	if !filereadable(value) && !isdirectory(value)
		echom 'Citation: file not found: ' .. value
		return
	endif
	if isdirectory(value)
		OpenExternal(value)
		return
	endif
	if IsTextFile(value)
		execute 'edit ' .. fnameescape(value)
	else
		OpenExternal(value)
	endif
enddef


def ChooseTarget(targets: list<dict<any>>)
	ClosePopup()
	var labels: list<string> = []
	for t in targets
		var prefix = t.kind == 'url' ? '[url] ' : '[file] '
		labels->add(prefix .. t.value)
	endfor
	if !has('popupwin')
		var menu: list<string> = ['Citation targets']
		var i = 0
		for label in labels
			i += 1
			menu->add(i .. '. ' .. label)
		endfor
		var choice = inputlist(menu)
		if choice > 0 && choice <= len(targets)
			OpenTarget(targets[choice - 1])
		endif
		return
	endif
	var Callback = (id: number, result: number) => {
		if result > 0 && result <= len(targets)
			OpenTarget(targets[result - 1])
		endif
	}
	popup_menu(labels, {
		callback: Callback,
		title: ' Citation ',
		line: 'cursor+1',
		col: 'cursor',
		pos: 'topleft',
		posinvert: true,
		maxheight: get(g:, 'notebox_citation_popup_maxheight', 20),
		maxwidth: get(g:, 'notebox_citation_popup_maxwidth', 100),
		border: [],
		padding: [0, 1, 0, 1],
		cursorline: 1,
		scrollbar: 1,
		mapping: 0,
	})
enddef


export def OpenAtCursor(key: string = ''): number
	var k = key == '' ? KeyAtCursor() : key
	var entries = EntriesFor(k)
	if empty(entries)
		if k == ''
			echom 'Citation: no @key under cursor'
		else
			var bibs = BibFiles()
			if empty(bibs)
				echom 'Citation: no bibliography in note header'
			else
				echom 'Citation: @' .. substitute(k, '^@', '', '')
					.. ' not found in ' .. join(bibs, ', ')
			endif
		endif
		return 0
	endif
	var entry = BestEntry(entries)
	var targets = TargetsFor(entry)
	if empty(targets)
		echom 'Citation: @' .. get(entry, 'key', '') .. ' has no file/url'
		return 0
	endif
	var setting = get(g:, 'notebox_citation_openfilesetting', 0)
	if setting == 1
		OpenTarget(targets[0])
		ClosePopup()
	elseif setting == 2
		for t in targets
			OpenTarget(t)
		endfor
		ClosePopup()
	elseif len(targets) == 1
		OpenTarget(targets[0])
		ClosePopup()
	else
		ChooseTarget(targets)
	endif
	return 1
enddef


def PopupOpen(): bool
	return popup_id > 0 && !empty(popup_getpos(popup_id))
enddef


export def ClosePopup()
	if popup_id > 0
		if !empty(popup_getpos(popup_id))
			popup_close(popup_id)
		endif
		popup_id = 0
	endif
	if popup_buf > 0 && bufexists(popup_buf) != 0
		execute 'silent! bwipeout! ' .. popup_buf
	endif
	popup_buf = 0
	popup_key = ''
enddef


def ShowEntry(entry: dict<any>)
	if !has('popupwin')
		echom join(get(entry, 'lines', []), ' | ')
		return
	endif
	var key: string = get(entry, 'key', '')
	if PopupOpen() && popup_key == key
		return
	endif
	ClosePopup()
	var lines: list<string> = get(entry, 'lines', [])
	while !empty(lines) && trim(lines[-1]) == ''
		lines = lines[: -2]
	endwhile
	if empty(lines)
		return
	endif
	var buf = bufadd('')
	bufload(buf)
	setbufvar(buf, '&buftype', 'nofile')
	setbufvar(buf, '&bufhidden', 'wipe')
	setbufvar(buf, '&swapfile', false)
	setbufvar(buf, '&buflisted', false)
	setbufvar(buf, '&modifiable', true)
	deletebufline(buf, 1, '$')
	setbufline(buf, 1, lines)
	setbufvar(buf, '&modifiable', false)
	setbufvar(buf, '&filetype', 'bib')
	var title = ' @' .. key .. ' '
	var bibs = BibFiles()
	if len(bibs) > 1
		title = ' @' .. key .. ' - ' .. fnamemodify(get(entry, 'bibfile', ''), ':t') .. ' '
	endif
	var maxwidth = get(g:, 'notebox_citation_popup_maxwidth', 100)
	if &columns > 0
		maxwidth = max([10, min([maxwidth, &columns - 4])])
	endif
	var maxheight = get(g:, 'notebox_citation_popup_maxheight', 20)
	if &lines > 0
		maxheight = max([3, min([maxheight, &lines - 4])])
	endif
	popup_id = popup_create(buf, {
		line: 'cursor+1',
		col: 'cursor',
		pos: 'topleft',
		posinvert: true,
		maxwidth: maxwidth,
		maxheight: maxheight,
		scrollbar: 1,
		wrap: 1,
		border: [],
		padding: [0, 1, 0, 1],
		close: 'click',
		title: title,
	})
	popup_key = key
	popup_buf = buf
enddef


export def PeekAtCursor(key: string = ''): number
	var k = key == '' ? KeyAtCursor() : key
	var entries = EntriesFor(k)
	if empty(entries)
		ClosePopup()
		return 0
	endif
	ShowEntry(BestEntry(entries))
	return 1
enddef


export def Cancel()
	var t = get(b:, 'notebox_citation_timer', -1)
	if t >= 0
		timer_stop(t)
		b:notebox_citation_timer = -1
	endif
enddef


export def CancelAndClose()
	Cancel()
	ClosePopup()
enddef


export def Schedule()
	Cancel()
	if !get(g:, 'notebox_citation_popup', 1)
		return
	endif
	if mode() != 'n'
		return
	endif
	var key = KeyAtCursor()
	if key == ''
		ClosePopup()
		return
	endif
	if PopupOpen() && popup_key == key
		return
	endif
	ClosePopup()
	var delay = get(g:, 'notebox_citation_popup_delay', 600)
	if delay <= 0
		PeekAtCursor()
		return
	endif
	b:notebox_citation_pos = getcurpos()
	b:notebox_citation_win = win_getid()
	b:notebox_citation_timer = timer_start(delay, function('noteboxcitation#Fire'))
enddef


export def Fire(timer: number)
	if get(b:, 'notebox_citation_timer', -1) != timer
		return
	endif
	b:notebox_citation_timer = -1
	if win_getid() != get(b:, 'notebox_citation_win', 0)
		return
	endif
	if getcurpos() != get(b:, 'notebox_citation_pos', [])
		return
	endif
	if mode() != 'n'
		return
	endif
	PeekAtCursor()
enddef


export def SetupBuffer()
	augroup NoteboxCitationBuffer
		autocmd! * <buffer>
		autocmd BufEnter,WinEnter,CursorMoved <buffer> call noteboxcitation#Schedule()
		autocmd BufLeave,WinLeave <buffer> call noteboxcitation#CancelAndClose()
	augroup END
enddef
