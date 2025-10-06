" NCC (Neo Claude Code) - Plugin loader

if exists('g:loaded_ncc')
  finish
endif
let g:loaded_ncc = 1

" Plugin will be loaded via require('ncc').setup() in user's config
" Commands will be created after setup
