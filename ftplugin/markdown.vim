vim9script noclear

var plugindir = expand('<sfile>:p:h:h')
if exists("b:did_notebox_ftplugin")
	finish
endif

b:did_notebox_ftplugin = 1

# Mutlak, sadelestirilmis yol (sondaki / kirpulir).
def AbsPath(path: string): string
	var expanded = expand(path)
	if expanded == ''
		expanded = path
	endif
	var full = simplify(fnamemodify(expanded, ':p'))
	if len(full) > 1 && full =~# '/$'
		full = substitute(full, '/$', '', '')
	endif
	return full
enddef


# Aktif not kutusu (g:notes_directory). Tanimsizsa Vim'in calisma dizini.
def BoxDir(): string
	var box = exists('g:notes_directory') ? g:notes_directory : ''
	if trim(box) == ''
		box = getcwd()
	endif
	return AbsPath(box)
enddef


# g:pdfdir / g:docdir goreli ise aktif kutunun altinda cozulur; boylece her
# kutunun kendi pdfs/docs dizini olur.  Mutlak yol verilirse aynen kullanilir.
def ResolveDir(value: string): string
	var raw = trim(value)
	if raw == ''
		raw = getcwd()
	endif
	if raw !~# '^/' && raw !~# '^\a:[\\/]' && raw !~# '^\~' && raw !~# '^\$'
		raw = BoxDir() .. '/' .. raw
	endif
	return AbsPath(raw)
enddef


def IsAbsolutePath(value: string): bool
	return value =~# '^/' || value =~# '^\a:[\\/]'
		|| value =~# '^\~' || value =~# '^\$'
enddef


def PdfDir(): string
	var value = get(g:, 'pdfdir', 'pdfs')
	if trim(value) == ''
		value = 'pdfs'
	endif
	return ResolveDir(value)
enddef


def DocDir(): string
	var value = get(g:, 'docdir', 'docs')
	if trim(value) == ''
		value = 'docs'
	endif
	return ResolveDir(value)
enddef


def BibDir(): string
	var value = get(g:, 'bibfiles_directory', 'bibfiles')
	if trim(value) == ''
		value = 'bibfiles'
	endif
	return ResolveDir(value)
enddef


def EnsureDir(path: string): string
	if !isdirectory(path)
		if mkdir(path, 'p') != 1
			echom 'Dizin olusturulamadi: ' .. path
		endif
	endif
	return path
enddef


def IsNewerFile(file1: string, file2: string): number
	var t1 = getftime(file1)
	var t2 = getftime(file2)
	if t1 < 0
		return 2
	endif
	if t2 < 0 || t1 > t2
		return 1
	endif
	return 0
enddef

def Convert2Pdf(mdfile: string, pdffile: string): string
	var src = AbsPath(mdfile)
	var out = AbsPath(pdffile)
	EnsureDir(fnamemodify(out, ':h'))
	if IsNewerFile(src, out) == 1
		var cmd = 'pandoc -f markdown -t pdf ' .. shellescape(src)
			.. ' -o ' .. shellescape(out)
			.. ' --filter pandoc-plot --filter pandoc-crossref'
			.. ' --lua-filter ' .. shellescape(plugindir .. '/plugin/scripts/mermaid-figures.lua')
			.. ' --lua-filter ' .. shellescape(expand('$HOME/.bin/links-to-pdf.lua'))
			.. ' --table-caption-position=below'
			.. ' --figure-caption-position=below --citeproc'
		var res = system(cmd)
		echom "Doing the convertion"
		echom res
		return res
	endif
	echom "Convertion is not needed"
	return "Convertion is not needed"
enddef


def Convert2Presentation(mdfile: string, pdffile: string): string
	var src = AbsPath(mdfile)
	var out = AbsPath(pdffile)
	EnsureDir(fnamemodify(out, ':h'))
	if IsNewerFile(src, out) == 1
		var cmd = 'pandoc -f markdown -t beamer ' .. shellescape(src)
			.. ' -V theme:Warsaw -o ' .. shellescape(out)
			.. ' --template eisvogel'
			.. ' --filter pandoc-plot --filter pandoc-crossref'
			.. ' --lua-filter ' .. shellescape(plugindir .. '/plugin/scripts/mermaid-figures.lua')
			.. ' --lua-filter ' .. shellescape(expand('$HOME/.bin/links-to-pdf.lua'))
			.. ' --table-caption-position=below'
			.. ' --figure-caption-position=below --citeproc'
		var res = system(cmd)
		echom "Doing the convertion-Presentation"
		echom res
		return res
	endif
	echom "Convertion is not needed"
	return "Convertion is not needed"
enddef


def Convert2Doc(mdfile: string, docfile: string): string
	var src = AbsPath(mdfile)
	var out = AbsPath(docfile)
	EnsureDir(fnamemodify(out, ':h'))
	if IsNewerFile(src, out) == 1
		var cmd = 'pandoc -f markdown+implicit_figures+table_captions -t docx '
			.. shellescape(src) .. ' -o ' .. shellescape(out)
			.. ' --filter pandoc-plot --filter pandoc-crossref'
			.. ' --lua-filter ' .. shellescape(plugindir .. '/plugin/scripts/mermaid-figures.lua')
			.. ' --lua-filter ' .. shellescape(expand('$HOME/.bin/links-to-pdf.lua'))
			.. ' --lua-filter ' .. shellescape(expand('$HOME/.bin/table-border.lua'))
			.. ' --table-caption-position=below'
			.. ' --figure-caption-position=below --citeproc'
			.. ' --reference-doc=' .. shellescape(plugindir .. '/ftplugin/yeni-reference.docx')
		var res = system(cmd)
		echom "Doing the convertion"
		echom res
		return res
	endif
	echom "Convertion is not needed"
	return "Convertion is not needed"
enddef

def Launch(app: string, file: string)
	var job = job_start([app, file], {stoponexit: ''})
	if job_status(job) == 'fail'
		echom 'Uygulama baslatilamadi: ' .. app .. ' (' .. file .. ')'
	endif
enddef


def ViewPdf(mdfile: string)
	var pdffile = PdfDir() .. '/' .. fnamemodify(mdfile, ':t:r') .. '.pdf'
	Convert2Pdf(mdfile, pdffile)
	Launch('zathura', pdffile)
enddef


def ViewPresentation(mdfile: string)
	var pdffile = PdfDir() .. '/' .. fnamemodify(mdfile, ':t:r') .. '.pdf'
	Convert2Presentation(mdfile, pdffile)
	Launch('zathura', pdffile)
enddef


def ViewDoc(mdfile: string)
	var docfile = DocDir() .. '/' .. fnamemodify(mdfile, ':t:r') .. '.docx'
	Convert2Doc(mdfile, docfile)
	Launch('onlyOffice.AppImage', docfile)
enddef


# Bare ad -> dir altinda; mutlak/~/$ ile baslayan yol oldugu gibi. Uzanti
# verilmemisse ext eklenir.
def OutputPath(name: string, dir: string, ext: string): string
	var raw = trim(name)
	if raw == ''
		return ''
	endif
	if raw !~# '^/' && raw !~# '^\a:[\\/]' && raw !~# '^\~' && raw !~# '^\$'
		raw = dir .. '/' .. raw
	endif
	var path = AbsPath(raw)
	if fnamemodify(path, ':e') == ''
		path = path .. ext
	endif
	return path
enddef


def SaveAsAndView(mdfile: string): string
	var filetype = str2nr(input("Please select filetype, 1-pdf or 2-doc \n choicenumber?:"))
	if filetype != 1 && filetype != 2
		echom "\nNo Valid Choice is made"
		return "No Valid Choice is made"
	endif
	var dir = filetype == 1 ? PdfDir() : DocDir()
	var name = input($"Output filename (bare name -> {dir}; absolute path used as-is): ")
	if filetype == 1
		var pdffile = OutputPath(name, PdfDir(), '.pdf')
		if pdffile == ''
			echom "\nNo filename is given"
			return "No filename is given"
		endif
		Convert2Pdf(mdfile, pdffile)
		echom $"Document is saved as {pdffile}"
		Launch('zathura', pdffile)
		return $"\nDocument is saved as {pdffile}"
	endif
	var docfile = OutputPath(name, DocDir(), '.docx')
	if docfile == ''
		echom "\nNo filename is given"
		return "No filename is given"
	endif
	Convert2Doc(mdfile, docfile)
	echom $"Document is saved as {docfile}"
	Launch('onlyOffice.AppImage', docfile)
	return $"\nDocument is saved as {docfile}"
enddef

def AreYouSure(action: string): number
	var res = input($"Are you sure to {action}? (y/n): ")
	if res == "y"
		#echo " -> Done!"
		return 1
	endif
	if res == "n"
		#echo " -> Not Done!"
		return 0
	endif
	if res != "y" && res != "n"
		#echo " -> Not Understood"
		return -1
	endif
	return -2
enddef

#def DeleteCurrentNote()
#	var sure = AreYouSure("delete current note")
#	if sure == 1
#		delete(expand('%')) | bdelete!
#		echo " -> Current Note Deleted"
#	else
#		echo " -> Note not deleted"
#	endif
#enddef
def DeleteCurrentNote()
    var sure = AreYouSure("delete current note")
    if sure != 1
        echo " -> Note not deleted"
        return
    endif
    
    var current_file = expand('%')
    var bib_files_deleted = []
    var bib_path = ''
    
    # Read the first few lines to check for YAML header
    var lines = readfile(current_file, '', 50)
    var in_yaml = 0
    
    for line in lines
        if line =~ '^---$'
            if in_yaml == 0
                in_yaml = 1
            else
                break
            endif
        elseif in_yaml == 1
            # Look for bibliography: or bibfile: field
            if line =~ '^bibliography:\s*'
                bib_path = substitute(line, '^bibliography:\s*', '', '')
                break
            elseif line =~ '^bibfile:\s*'
                bib_path = substitute(line, '^bibfile:\s*', '', '')
                break
            endif
        endif
    endfor
    
    # Get file directory and base name once
    var file_dir = fnamemodify(current_file, ':h')
    var file_base = fnamemodify(current_file, ':t:r')
    
    # If bibliography/bibfile found, construct full path
    if bib_path != ''
        # Remove quotes if present
        bib_path = substitute(bib_path, '^"', '', '')
        bib_path = substitute(bib_path, '"$', '', '')
        bib_path = substitute(bib_path, "^'", '', '')
        bib_path = substitute(bib_path, "'$", '', '')
        
        var bib_fullpath = bib_path
        if IsAbsolutePath(bib_fullpath)
            bib_fullpath = expand(bib_fullpath)
        else
            bib_fullpath = file_dir .. '/' .. bib_path
        endif
        var bib_abs_path = fnamemodify(bib_fullpath, ':p')
        
        # Check if BibTeX file exists and delete it
        if filereadable(bib_abs_path)
            delete(bib_abs_path)
            add(bib_files_deleted, bib_abs_path)
        endif
    endif
    
    # Also check for BibTeX file with same name in the configured bib dir
    var bib_dir = BibDir()
    var bib_same_name = bib_dir .. '/' .. file_base .. '.bib'
    var bib_same_name_abs = fnamemodify(bib_same_name, ':p')
    
    if filereadable(bib_same_name_abs)
        delete(bib_same_name_abs)
        add(bib_files_deleted, bib_same_name_abs)
    endif
    
    # Delete the note
    delete(current_file)
    bdelete!
    echo " -> Current Note Deleted"
    
    if !empty(bib_files_deleted)
        echo " -> BibTeX file(s) deleted:"
        for bib in bib_files_deleted
            echo "    - " .. bib
        endfor
    else
        echo " -> No associated BibTeX files found"
    endif
enddef
command -buffer -nargs=0 Viewpdf :call ViewPdf(expand("%"))
command -buffer -nargs=0 Viewdoc :call ViewDoc(expand("%"))
command -buffer -nargs=0 Saveas :call SaveAsAndView(expand("%"))
command -buffer -nargs=0 Viewpresentation :call ViewPresentation(expand("%"))

# Not bağlantıları: popup liste (quickfix değil)
if !hasmapto('<Plug>NoteLinks;')
	execute 'nnoremap <buffer> <unique> '
		.. get(g:, 'notelinks_map', '<Leader>ll') .. ' <Plug>NoteLinks;'
endif
if !hasmapto('<Plug>IndexLinks;')
	execute 'nnoremap <buffer> <unique> '
		.. get(g:, 'notelinks_index_map', '<Leader>li') .. ' <Plug>IndexLinks;'
endif
nnoremap <buffer> <Plug>NoteLinks; :<C-U>NoteLinks<CR>
nnoremap <buffer> <Plug>IndexLinks; :<C-U>IndexLinks<CR>

# Atiflar: bgx ile bibfile hedefini ac, istege bagli popup eslemesi.
var citation_open_map = get(g:, 'notebox_citation_map', 'bgx')
if citation_open_map != ''
		&& !hasmapto('<Plug>CitationOpen;')
		&& maparg(citation_open_map, 'n') == ''
	execute 'nnoremap <buffer> <unique> '
		.. citation_open_map .. ' <Plug>CitationOpen;'
endif
var citation_peek_map = get(g:, 'notebox_citation_peek_map', '')
if citation_peek_map != ''
		&& !hasmapto('<Plug>CitationPeek;')
		&& maparg(citation_peek_map, 'n') == ''
	execute 'nnoremap <buffer> <unique> '
		.. citation_peek_map .. ' <Plug>CitationPeek;'
endif

if !hasmapto('<Plug>Viewpdf;')
	map <buffer> <unique> <Leader>v <Plug>Viewpdf
endif

if !hasmapto('<Plug>ViewPresentation;')
	map <buffer> <unique> <Leader>vp <Plug>Viewpresentation
endif

if !hasmapto('<Plug>Viewdoc;')
	map <buffer> <unique> <Leader>vd <Plug>Viewdoc
endif

if !hasmapto('<Plug>DeleteNote;')
	map <buffer> <unique> <Leader>dn <Plug>Deletenote
endif

if !hasmapto('<Plug>Saveas;')
	map <buffer> <unique> <Leader>sa <Plug>Saveas
endif

nnoremap <buffer> <Plug>Viewpdf :call <SID>ViewPdf(expand("%"))<CR>
nnoremap <buffer> <Plug>Viewpresentation :call <SID>ViewPresentation(expand("%"))<CR>
nnoremap <buffer> <Plug>Viewdoc :call <SID>ViewDoc(expand("%"))<CR>
nnoremap <buffer> <Plug>Deletenote :call <SID>DeleteCurrentNote()<CR>
nnoremap <buffer> <Plug>Saveas :call <SID>SaveAsAndView(expand("%"))<CR>
