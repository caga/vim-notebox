vim9script
import autoload 'noteboxinstitution.vim'

# vim-notebox icin getKosgebNotes.py entegrasyonu (asenkron).
# Bir ulke icin KOSGEB "Bilgi Notu" DOCX'lerini
# (data/{iso3}/gbn/kosgeb) notlara cevirir, notlari ulke kosgeb hub'ina
# baglar ve o hub notunu acar. Islem arka planda calisir; vim donmaz.
# g:kosgeb_async = 0 ile senkron davranisa donulur.

var cdir = expand('<sfile>:p:h') .. '/scripts'

if !exists('g:kosgeb_python')
	g:kosgeb_python = cdir .. '/venv/bin/python3'
endif

if !exists('g:kosgeb_script')
	g:kosgeb_script = cdir .. '/getKosgebNotes.py'
endif

var spec = {
	key: 'kosgeb',
	cmd: 'Kosgeb',
	script: 'getKosgebNotes.py',
	label: 'KOSGEB',
	dir: cdir,
	fetch_map: '<Leader>tk',
	delete_map: '<Leader>tkd',
}

def g:KosgebFetch(country: string)
	noteboxinstitution.Fetch(spec, country)
enddef


def g:KosgebDelete(country: string)
	noteboxinstitution.Delete(spec, country)
enddef


command -nargs=? Kosgebfetch call g:KosgebFetch(<q-args>)
command -nargs=? Kosgebdelete call g:KosgebDelete(<q-args>)

nnoremap <unique> <Plug>Kosgebfetch; :Kosgebfetch<CR>
if !hasmapto('<Plug>Kosgebfetch;')
	execute 'nnoremap <unique> ' .. get(g:, 'kosgeb_fetch_map', spec.fetch_map)
		.. ' <Plug>Kosgebfetch;'
endif

nnoremap <unique> <Plug>Kosgebdelete; :Kosgebdelete<CR>
if !hasmapto('<Plug>Kosgebdelete;')
	execute 'nnoremap <unique> ' .. get(g:, 'kosgeb_delete_map', spec.delete_map)
		.. ' <Plug>Kosgebdelete;'
endif
