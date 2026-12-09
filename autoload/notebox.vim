vim9script

const NB_PLUGIN_DIR = expand('<sfile>:p:h:h') .. '/plugin'

# Command-line messages for the data fetchers.
#
# Every wrapper calls one of the exported helpers so the command line shows
# which Python script is running and what it does:
#
#   getDbn.py — Dışişleri Bakanlığı ülke notları — Ülke (iso3/ad):
#   getDbn.py — Dışişleri Bakanlığı ülke notları — Nepal çalışıyor...
#
# g:notebox_fetch_desc can override or extend the descriptions; unknown
# scripts simply show their file name.  g:notebox_verbose = 0 suppresses the
# start/step/check messages (the prompts still include script and description).

const DEFAULT_DESC: dict<string> = {
	'getCountry.py': 'tüm otomatik ülke notları',
	'getDbn.py': 'Dışişleri Bakanlığı ülke notları',
	'getData.py': 'Dünya Bankası göstergeleri',
	'getLeaders.py': 'CIA World Leaders — liderler ve kabine',
	'getUlkeTrapor.py': 'dış ticaret rakamları (tablo + şekil)',
	'getIkiliRapor.py': 'ikili ticaret rakamları',
	'getTbupNotes.py': 'Ticaret Bakanlığı ülke profili',
	'getTubitakNotes.py': 'TÜBİTAK bilgi notları',
	'getKosgebNotes.py': 'KOSGEB bilgi notları',
	'getTuysgmNotes.py': 'TÜYSGM bilgi notları',
	'getOtherBns.py': 'diğer kurum bilgi notları',
	'getMap.py': 'ülke haritası',
	'getTbupPdf.py': 'ülke profili PDF indirme',
	'generateCv.py': 'CV tablosu',
	'wbTable.py': 'WB gösterge tablosu',
	'exportObnHtml.py': 'OBN HTML dışa aktarımı',
}

g:notebox_fetch_desc = extend(copy(DEFAULT_DESC),
	get(g:, 'notebox_fetch_desc', {}))


def Verbose(): bool
	return get(g:, 'notebox_verbose', 1) != 0
enddef


export def Desc(script: string): string
	var desc = get(g:notebox_fetch_desc, script, '')
	return desc == '' ? script : desc
enddef


export def Label(script: string): string
	return printf('%s — %s', script, Desc(script))
enddef


export def Prompt(script: string, subject: string = 'Ülke (iso3/ad)'): string
	return Label(script) .. ' — ' .. subject .. ': '
enddef


export def DeletePrompt(script: string,
		subject: string = 'Ülke (iso3/ad)'): string
	return Label(script) .. ' siliniyor — ' .. subject .. ': '
enddef


# "Yeni Zelanda 2025" -> ["Yeni Zelanda", "2025"]; yil yoksa ikinci oge ''.
export def SplitYear(args: string): list<string>
	var parts = split(args)
	if !empty(parts) && parts[-1] =~ '^\d\{4}$'
		return [join(parts[0 : -2]), parts[-1]]
	endif
	return [args, '']
enddef


export def RequireYear(script: string, year: string): string
	if year != ''
		return year
	endif
	return trim(input(Prompt(script, 'Yıl (2025 gibi)')))
enddef


export def Busy(script: string, subject: string)
	if !Verbose()
		return
	endif
	echom Label(script) .. ' — ' .. subject .. ' çalışıyor...'
enddef


export def Checking(script: string)
	if !Verbose()
		return
	endif
	echom Label(script) .. ' — mevcut rapor kontrol ediliyor...'
enddef


export def Step(line: string)
	if !Verbose()
		return
	endif
	var m = matchlist(line, '^=== \(\S\+\.py\)')
	if !empty(m)
		echom Label(m[1])
		return
	endif
	m = matchlist(line, '^--- \(\S\+\.py\): \(.*\)$')
	if !empty(m)
		echom printf('%s — %s', m[1], m[2])
	endif
enddef


# WorldBank JSON önbelleği (data/<iso3>/wbdata/) hakkında bilgi.
#
# `getData.py --check` ağa çıkmaz ve hiçbir şey yazmaz; silme onaylarında
# klasörü ve dosya sayısını göstermek için kullanılır.  Vim tarafında ayrıca
# ISO3 çözümlemesi yok, ülke adını betik çözer.
export def WbCacheInfo(name: string, box: string): dict<any>
	var res = {dir: '', rel: '', files: 0, exists: false}
	if !exists('g:wb_script')
		return res
	endif
	var script = expand(g:wb_script)
	if script == '' || !filereadable(script)
		return res
	endif
	var python = expand(get(g:, 'wb_python', 'python3'))
	var out = systemlist([python, script, name, '--box', box, '--check'])
	for line in out
		if line =~ '^WB_DATA_DIR: '
			res.dir = substitute(line, '^WB_DATA_DIR: ', '', '')
		elseif line =~ '^WB_DATA_REL: '
			res.rel = substitute(line, '^WB_DATA_REL: ', '', '')
		elseif line =~ '^WB_DATA_FILES: '
			res.files = str2nr(split(
				substitute(line, '^WB_DATA_FILES: ', '', ''), '/')[0])
		elseif line =~ '^WB_DATA_EXISTS: '
			res.exists = str2nr(
				substitute(line, '^WB_DATA_EXISTS: ', '', '')) == 1
		endif
	endfor
	# `WB_DATA_FILES` yalnızca şablon göstergelerini sayar; onayda klasördeki
	# gerçek dosya sayısı gösterilsin (manifest.json dahil).
	if res.exists && res.dir != ''
		res.files = len(glob(res.dir .. '/**/*.json', true, true))
	endif
	return res
enddef


# ------------------------------------------------------------------ headers
# Not basliklari plugin/skeletons/*.yaml dosyalarindan gelir.  Kutuya gore
# skeleton secimi .vim/vimrc icindeki g:notebox_box_skeletons sozlugu ile
# yapilir.  Secilen dosya Python betiklerine $NOTES_SKELETON ile aktarilir.

export def SkeletonDir(): string
	var dir = get(g:, 'notebox_skeleton_dir', '')
	if dir == ''
		dir = NB_PLUGIN_DIR .. '/skeletons'
	endif
	return simplify(expand(dir))
enddef


export def NormalizeBox(box: string): string
	return simplify(fnamemodify(expand(box), ':p'))
enddef


# g:bibfiles_directory: goreli deger aktif not kutusunun altinda cozulur;
# mutlak, ~ veya $ ile baslayan deger oldugu gibi kullanilir (pdfdir/docdir
# ile ayni kural).
export def IsAbsolutePath(value: string): bool
	return value =~ '^/' || value =~ '^\a:[\\/]'
		|| value =~ '^\~' || value =~ '^\$'
enddef


export def BibDir(box: string = ''): string
	var value = trim(get(g:, 'bibfiles_directory', 'bibfiles'))
	if value == ''
		value = 'bibfiles'
	endif
	if IsAbsolutePath(value)
		return simplify(expand(value))
	endif
	var base = box == '' ? expand(get(g:, 'notes_directory', '~/notes'))
		: expand(box)
	return simplify(base .. '/' .. value)
enddef


# Not basligina yazilacak bibliography degeri: goreli ayarda kutuya gore
# goreli kalir (orn. "bibfiles/1790.bib"); mutlak/~/$ ayarda tam yol yazilir.
export def BibYamlPath(bibfileName: string): string
	var value = trim(get(g:, 'bibfiles_directory', 'bibfiles'))
	if value == ''
		value = 'bibfiles'
	endif
	if IsAbsolutePath(value)
		return simplify(expand(value) .. '/' .. bibfileName)
	endif
	return simplify(value .. '/' .. bibfileName)
enddef


# YAML'daki bibliography degerini okunabilir bir yola cevirir.  Goreli deger
# once notun dizinine, sonra calisma dizinine gore denenir; bulunamazsa not
# dizini (yoksa kutu) esas alinir.  Mutlak/~/$ degerler oldugu gibi acilir.
export def ResolveBibPath(value: string, note_dir: string = ''): string
	var raw = trim(value)
	if raw == ''
		return ''
	endif
	if IsAbsolutePath(raw)
		return simplify(expand(raw))
	endif
	if note_dir != ''
		var candidate = simplify(expand(note_dir) .. '/' .. raw)
		if filereadable(candidate)
			return candidate
		endif
	endif
	if filereadable(expand(raw))
		return simplify(expand(raw))
	endif
	var box = expand(get(g:, 'notes_directory', ''))
	if box != '' && (note_dir == '' || simplify(expand(note_dir)) != box)
		var candidate = simplify(box .. '/' .. raw)
		if filereadable(candidate)
			return candidate
		endif
	endif
	var base = note_dir != '' ? expand(note_dir)
		: (box != '' ? box : expand('~/notes'))
	return simplify(base .. '/' .. raw)
enddef


export def ResolveSkeleton(value: string): string
	if value == ''
		return ''
	endif
	if value =~ '^/' || value =~ '^\~' || value =~ '/'
		return simplify(expand(value))
	endif
	return simplify(SkeletonDir() .. '/' .. value)
enddef


export def SkeletonFor(box: string): string
	var target = NormalizeBox(box)
	var base = fnamemodify(substitute(target, '/\+$', '', ''), ':t')
	var map = get(g:, 'notebox_box_skeletons', {})
	# Once tam yol eslesmesi, sonra yalin kutu adi eslesmesi.
	for [key, value] in items(map)
		if key =~ '/' || key =~ '^\~'
			if NormalizeBox(key) == target
				return ResolveSkeleton(value)
			endif
		endif
	endfor
	for [key, value] in items(map)
		if key !~ '/' && key !~ '^\~' && key == base
			return ResolveSkeleton(value)
		endif
	endfor
	return ResolveSkeleton(
		get(g:, 'notebox_default_skeleton', 'standard-note.yaml'))
enddef


export def ExportSkeleton(box: string): string
	var path = SkeletonFor(box)
	$NOTES_SKELETON = path
	$NOTES_SKELETON_DIR = SkeletonDir()
	$NOTES_SKELETON_DEFAULT = get(g:, 'notebox_default_skeleton',
		'standard-note.yaml')
	$NOTES_CITATION_STYLE = expand(get(g:, 'citation_style',
		NB_PLUGIN_DIR .. '/ieee-with-url.csl'))
	return path
enddef


export def CurrentSkeleton(): string
	return SkeletonFor(expand(get(g:, 'notes_directory', '~/notes')))
enddef


export def FrontMatterRange(lines: list<string>): list<number>
	if len(lines) < 2 || lines[0] !~ '^---\s*$'
		return []
	endif
	for i in range(1, len(lines) - 1)
		if lines[i] =~ '^---\s*$'
			return [1, i]
		endif
	endfor
	return []
enddef


export def YamlValue(key: string): string
	var lines = getline(1, '$')
	var r = FrontMatterRange(lines)
	if empty(r) || r[1] <= r[0]
		return ''
	endif
	var pat = '^' .. key .. '\s*:\s*\(.*\)$'
	for i in range(r[0], r[1] - 1)
		var m = matchlist(lines[i], pat)
		if !empty(m)
			var v = trim(m[1])
			v = substitute(v, '^"\(.*\)"$', '\1', '')
			v = substitute(v, '^''\(.*\)''$', '\1', '')
			return v
		endif
	endfor
	return ''
enddef


# YAML alanini liste olarak okur: tek deger, satir ici liste ([a, b]) veya
# blok liste (- a) desteklenir.  Basliklar tek tirnak/cift tirnak temizlenir.
export def YamlList(key: string): list<string>
	var lines = getline(1, '$')
	var r = FrontMatterRange(lines)
	if empty(r) || r[1] <= r[0]
		return []
	endif
	var pat = '^' .. key .. '\s*:\s*\(.*\)$'
	var values: list<string> = []
	var collecting = false
	for i in range(r[0], r[1] - 1)
		var line = lines[i]
		var m = matchlist(line, pat)
		if !empty(m)
			var v = trim(m[1])
			v = substitute(v, '^"\(.*\)"$', '\1', '')
			v = substitute(v, '^''\(.*\)''$', '\1', '')
			if v =~ '^\[.*\]$'
				var inner = strpart(v, 1, len(v) - 2)
				for item in split(inner, ',')
					var t = trim(item)
					t = substitute(t, '^"\(.*\)"$', '\1', '')
					t = substitute(t, '^''\(.*\)''$', '\1', '')
					if t != ''
						values->add(t)
					endif
				endfor
			elseif v != ''
				values->add(v)
			else
				collecting = true
			endif
			continue
		endif
		if collecting
			var bm = matchlist(line, '^\s*-\s*\(.*\)$')
			if !empty(bm)
				var t = trim(bm[1])
				t = substitute(t, '^"\(.*\)"$', '\1', '')
				t = substitute(t, '^''\(.*\)''$', '\1', '')
				if t != ''
					values->add(t)
				endif
			elseif line =~ '^\S'
				collecting = false
			endif
		endif
	endfor
	return values
enddef


# Aktif notun bibliography dosyalari.  Baslik bos/[] ise g:bibfile'a duser.
export def NoteBibFiles(note_dir: string = ''): list<string>
	var base = note_dir == '' ? expand('%:p:h') : expand(note_dir)
	var out: list<string> = []
	var seen: dict<bool> = {}
	for value in YamlList('bibliography')
		var resolved = ResolveBibPath(value, base)
		if resolved != '' && !has_key(seen, resolved)
			seen[resolved] = true
			out->add(resolved)
		endif
	endfor
	if empty(out)
		var fallback = trim(get(g:, 'bibfile', ''))
		if fallback != ''
			var resolved = ResolveBibPath(fallback, base)
			if resolved != '' && !has_key(seen, resolved)
				out->add(resolved)
			endif
		endif
	endif
	return out
enddef


export def SetYamlField(key: string, value: string)
	var lines = getline(1, '$')
	var r = FrontMatterRange(lines)
	var text = value == '' ? key .. ':' : key .. ': ' .. value
	if empty(r)
		append(0, ['---', text, '---', ''])
		return
	endif
	var pat = '^' .. key .. '\s*:'
	if r[1] > r[0]
		for i in range(r[0], r[1] - 1)
			if lines[i] =~ pat
				setline(i + 1, text)
				return
			endif
		endfor
	endif
	# Kapanis --- satirindan hemen once ekle.
	append(r[1], text)
enddef


export def RenderSkeleton(path: string, values: dict<string>): list<string>
	var lines = readfile(path)
	var out: list<string> = []
	var seen: dict<bool> = {}
	for line in lines
		var expanded = substitute(line, '{{plugin_dir}}', NB_PLUGIN_DIR, 'g')
		var m = matchlist(expanded,
			'^\([A-Za-z0-9_][A-Za-z0-9_-]*\):\s*\(.*\)$')
		if empty(m)
			out->add(expanded)
			continue
		endif
		var key = m[1]
		if has_key(values, key)
			out->add(values[key] == '' ? key .. ':' : key .. ': ' .. values[key])
		else
			out->add(expanded)
		endif
		seen[key] = true
	endfor
	# Skeleton'da bulunmayan degerleri kapanis --- satirindan once ekle.
	var close = -1
	if !empty(out)
		for i in range(0, len(out) - 1)
			if out[i] =~ '^---\s*$'
				close = i
			endif
		endfor
	endif
	for [key, value] in items(values)
		if has_key(seen, key)
			continue
		endif
		var text = value == '' ? key .. ':' : key .. ': ' .. value
		if close >= 0
			insert(out, text, close)
			close += 1
		else
			out->add(text)
		endif
	endfor
	return out
enddef
