" =============================================================================
" Vim/Neovim Configuration
" =============================================================================

if &compatible
  set nocompatible
endif

" Vim already searches ~/.vim/pack. Share those packages with Neovim.
if has('nvim')
    set packpath^=~/.vim
endif

" =============================================================================
" Basic Settings
" =============================================================================

filetype plugin indent on
syntax enable

" =============================================================================
" Display Settings
" =============================================================================
set nowrap                     " Don't wrap lines
set ruler                      " Show cursor position
set number                     " Show line numbers
set cursorline                 " Highlight current line
set laststatus=2               " Always show status line
set noshowmode                 " Don't show mode (lightline handles this)
set showcmd                    " Show command in status line
set wildmenu                   " Enhanced command completion

" Show whitespace characters
set list
set listchars=tab:>.,space:_,

" =============================================================================
" Search Settings
" =============================================================================
set hlsearch                   " Highlight search results
set incsearch                  " Incremental search
set ignorecase                 " Case insensitive search
set smartcase                  " Case sensitive if uppercase used

" =============================================================================
" Indentation Settings
" =============================================================================
set shiftwidth=4               " Indent width
set softtabstop=4              " Soft tab width
set tabstop=4                  " Tab width
set smarttab                   " Smart tab handling
set expandtab                  " Use spaces instead of tabs
set autoindent                 " Auto indent new lines
set smartindent                " Smart indenting

" =============================================================================
" System Integration
" =============================================================================
set clipboard+=unnamed         " Use system clipboard

" =============================================================================
" Persistent Undo
" =============================================================================
if has('persistent_undo')
  let s:undo_dir = expand('~/.local/share/nvim/undo')
  if !isdirectory(s:undo_dir)
    call mkdir(s:undo_dir, 'p', 0700)
  endif
  execute 'set undodir=' . s:undo_dir
  set undofile
endif

" =============================================================================
" Plugin Settings
" =============================================================================

" Lightline colorscheme
let g:lightline = {'colorscheme': 'wombat'}
