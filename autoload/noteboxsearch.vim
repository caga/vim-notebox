vim9script

# Not kutusunda içerik araması ve fuzzy popup seçimi.
#
# FindSearchFiles()  -> eşleşen dosyalar (quickfix ve picker ortak)
# BuildItems()       -> picker öğeleri (ilk eşleşen satır dahil)
# Pick()             -> içerik araması + noteboxlinks.Pick()

import autoload 'noteboxlinks.vim'

var last_keywords: string = ''
var last_items: list<dict<any>> = []
var last_fuzzy: string = ''
var last_box: string = ''


def RecordQuery(query: string)
	last_fuzzy = query
enddef


def NoteGlob(): string
	return shellescape(expand(get(g:, 'notes_directory', '~/notes'))) .. '/*.md'
enddef


def IgnoreCaseFlag(): string
	return get(g:, 'notesearchpick_ignore_case', 1) ? '-i ' : ''
enddef


def PickerTerms(keywords: string): list<string>
	var terms: list<string> = []
	for term in split(keywords, '\;')
		var trimmed = trim(term)
		if trimmed != ''
			terms->add(trimmed)
		endif
	endfor
	return terms
enddef


def SingleTermSearch(keyword: string): list<string>
	var results = systemlist('grep -l ' .. IgnoreCaseFlag()
		.. '-e ' .. shellescape(keyword) .. ' -- ' .. NoteGlob())
	if empty(results)
		echom $"NoteSearch: keyword: '{keyword}' returns no result"
		return []
	endif
	return results
enddef


def SingleTermSearchForFiles(keyword: string,
		files: list<string>): list<string>
	if empty(files)
		return []
	endif
	var cmd = 'grep -l ' .. IgnoreCaseFlag()
		.. '-e ' .. shellescape(keyword) .. ' --'
	for file in files
		cmd ..= ' ' .. shellescape(file)
	endfor
	var results = systemlist(cmd)
	if empty(results)
		echom $"NoteSearch: no result for keyword: {keyword}"
	endif
	return results
enddef


export def FindSearchFiles(keywords: string): list<string>
	var terms = PickerTerms(keywords)
	if empty(terms)
		echom 'NoteSearch: no keyword is given'
		return []
	endif
	if len(terms) == 1
		return SingleTermSearch(terms[0])
	endif
	var files = SingleTermSearch(terms[0])
	if empty(files)
		return []
	endif
	for keyword in terms[1 :]
		files = SingleTermSearchForFiles(keyword, files)
		if empty(files)
			return []
		endif
	endfor
	return files
enddef


def TitleOf(file: string): string
	var lines = readfile(file, '', 30)
	if len(lines) < 2 || trim(lines[0]) != '---'
		return fnamemodify(file, ':t:r')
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
	return fnamemodify(file, ':t:r')
enddef


def FirstMatches(file: string,
		terms: list<string>): list<dict<any>>
	var matches: list<dict<any>> = []
	for keyword in terms
		var out = systemlist('grep -n -m 1 ' .. IgnoreCaseFlag()
			.. '-e ' .. shellescape(keyword)
			.. ' -- ' .. shellescape(file) .. ' 2>/dev/null')
		if empty(out)
			matches->add({lnum: 1, text: ''})
			continue
		endif
		var m = matchlist(out[0], '^\(\d\+\):\(.*\)$')
		if empty(m)
			matches->add({lnum: 1, text: trim(out[0])})
		else
			matches->add({lnum: str2nr(m[1]), text: trim(m[2])})
		endif
	endfor
	return matches
enddef


def OpenItem(item: dict<any>)
	noteboxlinks.OpenItem(item)
enddef


export def BuildItems(files: list<string>,
		keywords: string): list<dict<any>>
	var terms = PickerTerms(keywords)
	var items: list<dict<any>> = []
	for file in files
		var title = TitleOf(file)
		var matches = FirstMatches(file, terms)
		var lnums: list<number> = []
		var snippets: list<string> = []
		for match in matches
			var lnum = get(match, 'lnum', 1)
			if index(lnums, lnum) < 0
				lnums->add(lnum)
			endif
			var text = get(match, 'text', '')
			if text != '' && index(snippets, text) < 0
				snippets->add(text)
			endif
		endfor
		if empty(lnums)
			lnums->add(1)
		endif
		sort(lnums, (a, b) => a - b)
		var target = fnamemodify(file, ':t')
		var label = title == '' ? target : title
		var line_text = join(mapnew(lnums, (_, n) => string(n)), '-')
		var display = printf('%s:%s  %s', target, line_text, label)
		items->add({
			label: label,
			target: target,
			kind: 'note',
			display: display,
			resolved: fnamemodify(file, ':p'),
			target_lnum: lnums[-1],
			search: join(snippets, ' '),
			source: file,
		})
	endfor
	return items
enddef


export def Pick(keywords: string)
	var files = FindSearchFiles(keywords)
	if empty(files)
		return
	endif
	var items = BuildItems(files, keywords)
	if empty(items)
		echom 'NoteSearch: no result'
		return
	endif
	last_keywords = keywords
	last_items = items
	last_fuzzy = ''
	last_box = expand(get(g:, 'notes_directory', '~/notes'))
	noteboxlinks.Pick(items, OpenItem,
		'Search: ' .. keywords,
		{on_query: RecordQuery})
enddef


export def PickLast(fresh: bool = false)
	if last_keywords == '' || empty(last_items)
		echom 'NoteSearch: no previous search'
		return
	endif
	if !fresh
		noteboxlinks.Pick(last_items, OpenItem,
			'Search: ' .. last_keywords,
			{initial_query: last_fuzzy, on_query: RecordQuery})
		return
	endif
	var cbox = expand(get(g:, 'notes_directory', '~/notes'))
	var usebox = last_box == '' ? cbox : last_box
	try
		g:notes_directory = usebox
		Pick(last_keywords)
	finally
		g:notes_directory = cbox
	endtry
enddef
