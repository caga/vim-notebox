vim9script

# Not bağlantılarını seçilebilir bir popup listesinde gösterir.
#
# Katmanlar:
#   ParseLines()/ParseFile()  yalnızca bağlantıları çıkarır
#   Pick()                    yalnızca popup listesini gösterir
#   OpenCurrent()/OpenFile()  ikisini birleştirir
#
# Quickfix veya location list kullanılmaz.

var active_popup: number = 0

const LINK_PATTERN = '!\=\[.\{-}\](.\{-})'
const IMAGE_EXT = ['jpg', 'jpeg', 'png', 'gif', 'svg', 'webp', 'bmp']
const TEXT_EXT = ['md', 'markdown', 'vim', 'txt', 'py', 'sh', 'bash',
	'zsh', 'bib', 'yaml', 'yml', 'json', 'toml', 'c', 'h', 'cpp',
	'hpp', 'cc', 'css', 'js', 'ts', 'html', 'lua', 'conf', 'ini',
	'tex']


def CleanTarget(target: string): string
	var t = trim(target)
	if len(t) >= 2 && t[0] == '<' && t[-1] == '>'
		t = strpart(t, 1, len(t) - 2)
	endif
	# Markdown başlığı: [metin](hedef "başlık")
	var m = matchlist(t, '^\(\S\+\)\s\+["'']')
	if !empty(m)
		t = m[1]
	endif
	return t
enddef


def TitleFromLines(lines: list<string>): string
	if len(lines) < 2 || trim(lines[0]) != '---'
		return ''
	endif
	for i in range(1, len(lines) - 1)
		if trim(lines[i]) == '---'
			break
		endif
		var m = matchlist(lines[i], '^title:\s*\(.*\)$')
		if !empty(m)
			var title = trim(m[1])
			if len(title) >= 2
				var q = title[0]
				if (q == '"' || q == "'") && title[-1] == q
					title = strpart(title, 1, len(title) - 2)
				endif
			endif
			return title
		endif
	endfor
	return ''
enddef


def IsTextFile(path: string): bool
	var ext = tolower(fnamemodify(path, ':e'))
	if ext == ''
		return true
	endif
	return index(TEXT_EXT, ext) >= 0
enddef


const TR_NORMALIZE = [
	['İ', 'i'], ['I', 'i'], ['ı', 'i'], ['Ş', 's'], ['ş', 's'],
	['Ğ', 'g'], ['ğ', 'g'], ['Ü', 'u'], ['ü', 'u'], ['Ö', 'o'],
	['ö', 'o'], ['Ç', 'c'], ['ç', 'c'],
]


def Normalize(s: string): string
	var t = s
	for pair in TR_NORMALIZE
		t = substitute(t, pair[0], pair[1], 'g')
	endfor
	return tolower(t)
enddef


# Sorgu karakterleri metinde sırayla geçiyorsa >= 0 puan döner.
export def FuzzyScore(query: string, text: string): number
	var q = Normalize(query)
	if q == ''
		return 0
	endif
	var t = Normalize(text)
	var qchars = split(q, '\zs')
	var tchars = split(t, '\zs')
	if empty(qchars) || empty(tchars)
		return -1
	endif
	var qi = 0
	var score = 0
	var prev = -2
	for i in range(0, len(tchars) - 1)
		if qi >= len(qchars)
			break
		endif
		if tchars[i] != qchars[qi]
			continue
		endif
		score += 10
		if prev >= 0 && i == prev + 1
			score += 15
		endif
		if i == 0 || tchars[i - 1] !~ '\w'
			score += 20
		endif
		if prev >= 0
			score -= i - prev - 1
		else
			score -= i
		endif
		prev = i
		qi += 1
	endfor
	if qi < len(qchars)
		return -1
	endif
	if stridx(t, q) >= 0
		score += 50
	endif
	return score
enddef


# Bağlantıları sorguya göre filtreler; puanı yüksek olan önce gelir.
export def FilterItems(items: list<dict<any>>,
		query: string): list<dict<any>>
	if query == ''
		return items
	endif
	var scored: list<dict<any>> = []
	var order = 0
	for item in items
		var label = get(item, 'label', '')
		var target = get(item, 'target', '')
		var kind = get(item, 'kind', '')
		var search = get(item, 'search', '')
		var label_score = FuzzyScore(query, label)
		var target_score = FuzzyScore(query, target)
		var kind_score = FuzzyScore(query, kind)
		var search_score = FuzzyScore(query, search)
		if max([label_score, target_score, kind_score, search_score]) >= 0
			var total = 0
			if label_score >= 0
				total += label_score * 2
			endif
			if target_score >= 0
				total += target_score
			endif
			if kind_score >= 0
				total += kind_score
			endif
			if search_score >= 0
				total += search_score
			endif
			scored->add({item: item, score: total, order: order})
		endif
		order += 1
	endfor
	sort(scored, (a, b) => a.score == b.score ? a.order - b.order : b.score - a.score)
	return mapnew(scored, (_, entry) => entry.item)
enddef


def EditTarget(resolved: string, item: dict<any>)
	execute 'edit ' .. fnameescape(resolved)
	var target_lnum = get(item, 'target_lnum', 0)
	if target_lnum > 0
		cursor(min([target_lnum, line('$')]), 1)
	endif
enddef


def OpenTarget(item: dict<any>)
	var kind = get(item, 'kind', '')
	var resolved = get(item, 'resolved', '')
	if kind == 'url'
		if !get(g:, 'notelinks_system_open', 1)
			echom resolved
			return
		endif
		var opener = get(g:, 'notelinks_open_command', 'xdg-open')
		if !executable(opener)
			echom 'NoteLinks: opener bulunamadı: ' .. opener
			return
		endif
		try
			job_start([opener, resolved])
		catch
			echom 'NoteLinks: açılamadı: ' .. resolved
		endtry
		return
	endif
	if kind == 'missing'
		echom 'NoteLinks: hedef bulunamadı: ' .. resolved
		return
	endif
	if !filereadable(resolved)
		echom 'NoteLinks: dosya bulunamadı: ' .. resolved
		return
	endif
	if get(g:, 'notelinks_system_open', 1) && !IsTextFile(resolved)
		var opener = get(g:, 'notelinks_open_command', 'xdg-open')
		if !executable(opener)
			EditTarget(resolved, item)
			return
		endif
		try
			job_start([opener, resolved])
		catch
			EditTarget(resolved, item)
		endtry
		return
	endif
	EditTarget(resolved, item)
enddef


export def OpenItem(item: dict<any>)
	OpenTarget(item)
enddef


# Satırlardan bağlantı kayıtlarını çıkarır. UI kullanmaz.
export def ParseLines(lines: list<string>, base_dir: string,
		include_backrefs: bool = false,
		source: string = ''): list<dict<any>>
	var items: list<dict<any>> = []
	var start = 0
	if len(lines) > 1 && trim(lines[0]) == '---'
		for i in range(1, len(lines) - 1)
			if trim(lines[i]) == '---'
				start = i + 1
				break
			endif
		endfor
	endif
	var fence = false
	if start >= len(lines)
		return items
	endif
	for lnum in range(start, len(lines) - 1)
		var line = lines[lnum]
		if line =~ '^\s*```' || line =~ '^\s*\~\~\~'
			fence = !fence
			continue
		endif
		if fence
			continue
		endif
		if !include_backrefs && line =~ '^#BackReferences'
			break
		endif
		var pos = 0
		while true
			var found = match(line, LINK_PATTERN, pos)
			if found < 0
				break
			endif
			var matched = matchstr(line, LINK_PATTERN, found)
			if matched == ''
				break
			endif
			pos = found + len(matched)
			var image = matched[0] == '!'
			var body = image ? strpart(matched, 1) : matched
			var sep = stridx(body, '](')
			if sep <= 0
				continue
			endif
			var label = trim(strpart(body, 1, sep - 1))
			var target = CleanTarget(strpart(body, sep + 2,
				len(body) - sep - 3))
			if target == '' || target[0] == '#'
				continue
			endif
			if image && !get(g:, 'notelinks_include_images', 1)
				continue
			endif
			var frag = ''
			var pathpart = target
			var hash = stridx(target, '#')
			if hash >= 0
				frag = strpart(target, hash)
				pathpart = strpart(target, 0, hash)
			endif
			if pathpart == ''
				continue
			endif
			var kind = 'file'
			var resolved = ''
			if pathpart =~ '^\a\+://' || pathpart =~ '^mailto:'
				if !get(g:, 'notelinks_include_external', 0)
					continue
				endif
				kind = 'url'
				resolved = pathpart
			else
				var raw = expand(pathpart)
				if raw !~ '^/' && raw !~ '^\~' && raw !~ '^\a:'
					raw = base_dir .. '/' .. raw
				endif
				resolved = simplify(fnamemodify(raw, ':p'))
				var ext = tolower(fnamemodify(resolved, ':e'))
				if !filereadable(resolved)
					kind = 'missing'
				elseif image || index(IMAGE_EXT, ext) >= 0
					kind = 'image'
				elseif ext == 'md' || ext == 'markdown'
					kind = 'note'
				else
					kind = 'file'
				endif
			endif
			if label == ''
				label = target
			endif
			var display = printf('%d [%s] %s → %s',
				lnum + 1, kind, label, target)
			items->add({
				kind: kind,
				label: label,
				target: target,
				resolved: resolved,
				source: source,
				lnum: lnum + 1,
				frag: frag,
				display: display,
			})
		endwhile
	endfor
	return items
enddef


export def ParseFile(path: string,
		include_backrefs: bool = false): list<dict<any>>
	var full = simplify(fnamemodify(expand(path), ':p'))
	if !filereadable(full)
		echom 'NoteLinks: dosya okunamadı: ' .. full
		return []
	endif
	var lines = readfile(full)
	return ParseLines(lines, fnamemodify(full, ':h'), include_backrefs, full)
enddef


# Genel popup seçici. Notebağlantısı bilgisi içermez.
def RenderLines(filtered: list<dict<any>>, selected: number): list<string>
	if empty(filtered)
		return ['  (eşleşme yok)']
	endif
	var lines: list<string> = []
	for i in range(0, len(filtered) - 1)
		var prefix = i == selected ? '> ' : '  '
		lines->add(prefix .. get(filtered[i], 'display',
			get(filtered[i], 'target', '')))
	endfor
	return lines
enddef


def PopupTitle(state: dict<any>): string
	var title = state.title == '' ? 'Links' : state.title
	if state.query != ''
		title ..= ' [' .. state.query .. ']'
	endif
	return ' ' .. title .. ' (' .. len(state.filtered) .. ') '
enddef


# Popup penceresinin görünen satır sayısı.  Henüz çizilmemişse
# ayarlanan azami yüksekliğe düşer.
def VisibleHeight(state: dict<any>): number
	var pos = popup_getpos(state.id)
	var height = get(pos, 'core_height', 0)
	if height <= 0
		height = get(g:, 'notelinks_maxheight', 20)
	endif
	return height
enddef


# Kaydırma çubuğuyla oynatılan gerçek konumu state'e aktarır.
def CurrentTop(state: dict<any>): number
	var pos = popup_getpos(state.id)
	if get(pos, 'visible', 0)
		return max([0, get(pos, 'firstline', 1) - 1])
	endif
	return state.top
enddef


def ClampTop(state: dict<any>, height: number)
	var max_top = max([0, len(state.filtered) - height])
	state.top = min([max([0, state.top]), max_top])
enddef


# Seçili satırı görünür alanda tutacak şekilde üst satırı kaydırır.
def EnsureVisible(state: dict<any>)
	var height = VisibleHeight(state)
	state.top = CurrentTop(state)
	ClampTop(state, height)
	if state.selected < state.top
		state.top = state.selected
	elseif state.selected >= state.top + height
		state.top = state.selected - height + 1
	endif
	ClampTop(state, height)
enddef


def RenderPopup(state: dict<any>)
	popup_settext(state.id, RenderLines(state.filtered, state.selected))
	popup_setoptions(state.id, {
		title: PopupTitle(state),
		firstline: state.top + 1,
	})
enddef


def MoveSelection(state: dict<any>, delta: number)
	if empty(state.filtered)
		return
	endif
	state.selected = min([max([0, state.selected + delta]),
		len(state.filtered) - 1])
	EnsureVisible(state)
	RenderPopup(state)
enddef


def QueryNoop(_query: string)
enddef


def RefreshFilter(state: dict<any>)
	state.filtered = FilterItems(state.items, state.query)
	state.selected = 0
	state.top = 0
	state.on_query(state.query)
	RenderPopup(state)
enddef


def FilterKey(id: number, key: string, state: dict<any>): bool
	if key == "\<Esc>" || key == "\<C-C>"
		popup_close(id, -1)
		return true
	endif
	if key == "\<CR>" || key == "\<NL>"
		if !empty(state.filtered)
			popup_close(id, state.selected + 1)
		endif
		return true
	endif
	if key == "\<Down>" || key == "\<C-N>"
		if !empty(state.filtered) && state.selected < len(state.filtered) - 1
			state.selected += 1
			EnsureVisible(state)
			RenderPopup(state)
		endif
		return true
	endif
	if key == "\<Up>" || key == "\<C-P>"
		if !empty(state.filtered) && state.selected > 0
			state.selected -= 1
			EnsureVisible(state)
			RenderPopup(state)
		endif
		return true
	endif
	if key == "\<PageDown>" || key == "\<C-F>" || key == "\<C-D>"
		MoveSelection(state, VisibleHeight(state))
		return true
	endif
	if key == "\<PageUp>" || key == "\<C-B>"
		MoveSelection(state, -VisibleHeight(state))
		return true
	endif
	if key == "\<ScrollWheelDown>"
		MoveSelection(state, 3)
		return true
	endif
	if key == "\<ScrollWheelUp>"
		MoveSelection(state, -3)
		return true
	endif
	if key == "\<BS>" || key == "\<C-H>"
		if state.query != ''
			state.query = strcharpart(state.query, 0,
				strchars(state.query) - 1)
			RefreshFilter(state)
		endif
		return true
	endif
	if key == "\<C-U>"
		if state.query != ''
			state.query = ''
			RefreshFilter(state)
		endif
		return true
	endif
	if strchars(key) == 1 && char2nr(key) >= 32
		state.query ..= key
		RefreshFilter(state)
		return true
	endif
	# Diğer özel tuşları tüket; varsayılan menü davranışına bırakma.
	return true
enddef


export def Pick(items: list<dict<any>>, OnSelect: func(dict<any>),
		title: string = '', opts: dict<any> = {}): number
	if empty(items)
		echom 'NoteLinks: bağlantı bulunamadı'
		return 0
	endif
	var initial_query = get(opts, 'initial_query', '')
	var OnQuery: func(string) = get(opts, 'on_query', QueryNoop)
	if !has('popupwin')
		var display = mapnew(items,
			(_, item) => get(item, 'display', get(item, 'target', '')))
		var menu = [title == '' ? 'Links' : title]
		var i = 0
		for line in display
			i += 1
			menu->add(printf('%d. %s', i, line))
		endfor
		var choice = inputlist(menu)
		if choice > 0 && choice <= len(items)
			OnSelect(items[choice - 1])
		endif
		return 0
	endif
	if active_popup > 0 && !empty(popup_getpos(active_popup))
		popup_close(active_popup)
	endif
	if !get(g:, 'notelinks_fuzzy', 1)
		var display = mapnew(items,
			(_, item) => get(item, 'display', get(item, 'target', '')))
		var choices = items
		var plain_id = popup_menu(display, {
			callback: (_id: number, result: number) => {
				active_popup = 0
				if result > 0 && result <= len(choices)
					OnSelect(choices[result - 1])
				endif
			},
			title: title == '' ? ' Links ' : ' ' .. title .. ' ',
			line: 'cursor+1',
			col: 'cursor',
			pos: 'topleft',
			posinvert: true,
			maxheight: get(g:, 'notelinks_maxheight', 20),
			maxwidth: 100,
			border: [],
			padding: [0, 1, 0, 1],
			cursorline: 1,
			scrollbar: 1,
			mapping: 0,
		})
		active_popup = plain_id
		return plain_id
	endif
	var state: dict<any> = {
		items: items,
		filtered: FilterItems(items, initial_query),
		query: initial_query,
		selected: 0,
		top: 0,
		title: title,
		id: 0,
		on_query: OnQuery,
	}
	var id = popup_menu(RenderLines(state.filtered, 0), {
		callback: (_id: number, result: number) => {
			active_popup = 0
			if result > 0 && result <= len(state.filtered)
				OnSelect(state.filtered[result - 1])
			endif
		},
		filter: (popup_id: number, key: string) => FilterKey(popup_id, key, state),
		title: PopupTitle(state),
		line: 'cursor+1',
		col: 'cursor',
		pos: 'topleft',
		posinvert: true,
		maxheight: get(g:, 'notelinks_maxheight', 20),
		maxwidth: 100,
		border: [],
		padding: [0, 1, 0, 1],
		cursorline: 0,
		scrollbar: 1,
		mapping: 0,
	})
	state.id = id
	active_popup = id
	return id
enddef


export def OpenFile(path: string, include_backrefs: bool = false)
	var full = simplify(fnamemodify(expand(path), ':p'))
	if !filereadable(full)
		echom 'NoteLinks: dosya okunamadı: ' .. full
		return
	endif
	var lines = readfile(full)
	var items = ParseLines(lines, fnamemodify(full, ':h'),
		include_backrefs, full)
	var title = TitleFromLines(lines)
	if title == ''
		title = fnamemodify(full, ':t')
	endif
	Pick(items, (item) => OpenTarget(item), title)
enddef


export def OpenCurrent(include_backrefs: bool = false)
	var path = expand('%:p')
	var base = path == '' ? getcwd() : fnamemodify(path, ':h')
	var lines = getline(1, '$')
	var items = ParseLines(lines, base, include_backrefs, path)
	var title = TitleFromLines(lines)
	if title == ''
		title = path == '' ? 'current buffer' : fnamemodify(path, ':t')
	endif
	Pick(items, (item) => OpenTarget(item), title)
enddef


def ResolveRef(ref: string): string
	var r = trim(ref)
	var box = expand(get(g:, 'notes_directory', '~/notes'))
	var candidates: list<string> = []
	if r =~ '^/' || r =~ '^\~' || r =~ '^\.' || r =~ '/'
		candidates->add(expand(r))
	endif
	if r =~ '^\d\+$'
		candidates->add(box .. '/' .. r .. '.md')
	endif
	candidates->add(box .. '/' .. r)
	candidates->add(box .. '/' .. r .. '.md')
	candidates->add(expand(r))
	for candidate in candidates
		if filereadable(candidate)
			return simplify(fnamemodify(candidate, ':p'))
		endif
	endfor
	return ''
enddef


# ref boşsa aktif buffer, değilse dosya yolu veya not id'si.
export def Open(ref: string = '', include_backrefs: bool = false)
	var r = trim(ref)
	if r == ''
		OpenCurrent(include_backrefs)
		return
	endif
	var path = ResolveRef(r)
	if path == ''
		echom 'NoteLinks: not bulunamadı: ' .. r
		return
	endif
	OpenFile(path, include_backrefs)
enddef


export def OpenIndex(include_backrefs: bool = false)
	var box = expand(get(g:, 'notes_directory', '~/notes'))
	OpenFile(box .. '/index.md', include_backrefs)
enddef
