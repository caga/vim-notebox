vim9script
import autoload 'noteboxinstitution.vim'

# vim-notebox icin getTubitakNotes.py entegrasyonu (asenkron).
# Bir ulke icin TUBITAK "Bilgi Notu" PDF'lerini
# (data/{iso3}/gbn/tubitak) notlara cevirir, notlari ulke tubitak hub'ina
# baglar ve o hub notunu acar. Islem arka planda calisir; vim donmaz.
# g:tubitak_async = 0 ile senkron davranisa donulur.

var cdir = expand('<sfile>:p:h') .. '/scripts'

if !exists('g:tubitak_python')
	g:tubitak_python = cdir .. '/venv/bin/python3'
endif

if !exists('g:tubitak_script')
	g:tubitak_script = cdir .. '/getTubitakNotes.py'
endif

var spec = {
	key: 'tubitak',
	cmd: 'Tubitak',
	script: 'getTubitakNotes.py',
	label: 'TUBITAK',
	dir: cdir,
	fetch_map: '<Leader>tu',
	delete_map: '<Leader>tud',
}

def g:TubitakFetch(country: string)
	noteboxinstitution.Fetch(spec, country)
enddef


def g:TubitakDelete(country: string)
	noteboxinstitution.Delete(spec, country)
enddef


command -nargs=? Tubitakfetch call g:TubitakFetch(<q-args>)
command -nargs=? Tubitakdelete call g:TubitakDelete(<q-args>)

nnoremap <unique> <Plug>Tubitakfetch; :Tubitakfetch<CR>
if !hasmapto('<Plug>Tubitakfetch;')
	execute 'nnoremap <unique> ' .. get(g:, 'tubitak_fetch_map', spec.fetch_map)
		.. ' <Plug>Tubitakfetch;'
endif

nnoremap <unique> <Plug>Tubitakdelete; :Tubitakdelete<CR>
if !hasmapto('<Plug>Tubitakdelete;')
	execute 'nnoremap <unique> ' .. get(g:, 'tubitak_delete_map', spec.delete_map)
		.. ' <Plug>Tubitakdelete;'
endif
