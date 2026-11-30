;;; The goonix packages of tcl-lsp, used by ../../flake.scm.  The sources
;;; are the flake's own tree, so the procedures here take them as
;;; arguments.

(define-module (tcl-lsp packages)
  #:use-module (guix packages)
  #:use-module (guix gexp)
  #:use-module (guix download)
  #:use-module (guix utils)
  #:use-module (guix search-paths)
  #:use-module (guix build-system cargo)
  #:use-module (guix build-system copy)
  #:use-module (guix build-system emacs)
  #:use-module (guix build-system trivial)
  #:use-module ((guix licenses) #:prefix license:)
  #:use-module (gnu packages bash)
  #:use-module (gnu packages compression)
  #:use-module (gnu packages emacs-xyz)
  #:use-module (gnu packages llvm)
  #:use-module (gnu packages pkg-config)
  #:use-module (gnu packages python-build)
  #:use-module (gnu packages python-xyz)
  #:use-module (gnu packages tcl)
  #:use-module (guix build-system pyproject)
  #:use-module (guix git-download)
  #:export (tcl-8.6.16
            tk-8.6.16
            tcl-9.0.4
            tk-9.0.4
            tclint
            nagelfar-full
            make-tcl-lsp
            make-emacs-tcl-lsp
            tcl-lsp-shell-variables
            tcllib-directory
            tk-library-directory))

(define (tcllib-directory tcllib)
  "The directory of TCLLIB's packages, relative to its output."
  (string-append "lib/tcllib" (package-version tcllib)))

(define (tk-library-directory tk)
  "The script library of TK, relative to its output."
  (string-append "lib/tk" (version-major+minor (package-version tk))))

(define (tcl-library-directory tcl)
  (string-append "lib/tcl" (version-major+minor (package-version tcl))))

(define (nagelfar-database tcl)
  "The nagelfar syntax database for the Tcl generation of TCL."
  (if (version>=? (package-version tcl) "9.0")
      "syntaxdb90.tcl"
      "syntaxdb86.tcl"))

;; The Tcl/Tk 8.6 patch release of the Nix flake's nixpkgs.  goonix's tcl and
;; tk are 8.6.12; the man pages of the two releases differ, and the
;; committed command database (crates/tcl-analysis/data/tcl86.json) is made
;; from 8.6.16's, so that one database serves both flakes.
(define tcl-8.6.16
  (package
    (inherit tcl)
    (version "8.6.16")
    (source
     (origin
       (inherit (package-source tcl))
       (uri (string-append "mirror://sourceforge/tcl/Tcl/" version
                           "/tcl" version "-src.tar.gz"))
       (sha256
        (base32 "198l5bf0njsy4vv7m1d5mxbngbf7nxck0mgv5qk3riki2yk8zjwi"))))))

(define tk-8.6.16
  (package
    (inherit tk)
    (version "8.6.16")
    (source
     (origin
       (inherit (package-source tk))
       (uri (string-append "mirror://sourceforge/tcl/Tcl/"
                           (version-prefix version 3) "/tk"
                           version "-src.tar.gz"))
       (sha256
        (base32 "1zp5lw2c973h7hbhhlj0mbbz4kcrx06w3hsbv2ck0jsxaz9r97xy"))
       (patches (list (local-file "patches/tk-8.6.13-find-library.patch")))))
    (inputs (modify-inputs (package-inputs tk)
              (replace "tcl" tcl-8.6.16)))))

;; Tcl/Tk 9.0, the release of the Nix flake's nixpkgs, for the Tcl 9 build
;; of the server and its command database.  The hashes are those of the
;; tarballs on SourceForge (nixpkgs' sha256 values for 9.0.4 are not file
;; hashes of these tarballs).
(define tcl-9.0.4
  (package
    (inherit tcl-8.6.16)
    (version "9.0.4")
    (source
     (origin
       (inherit (package-source tcl))
       (uri (string-append "mirror://sourceforge/tcl/Tcl/" version
                           "/tcl" version "-src.tar.gz"))
       (sha256
        (base32 "1sjifmzlcfsp69pm83f4gq1ln2jr6igyca823rfac0mw629d9bnh"))))
    ;; In a parallel make, Tcl 9 configures its bundled packages (thread)
    ;; before unix/tclsh exists, and their configure fails: "cannot find a
    ;; usable native Tcl 9 tclsh".
    ;; --disable-zipfs as nixpkgs: otherwise the bundled packages' configure
    ;; looks for a native Tcl 9 tclsh, and the one in the build tree cannot
    ;; load its libtcl9.0.so yet.
    (arguments
     (ensure-keyword-arguments
      (substitute-keyword-arguments (package-arguments tcl-8.6.16)
        ((#:configure-flags flags)
         `(cons "--disable-zipfs" ,flags))
        ;; The bundled packages' configure runs the tclsh of the build
        ;; tree, which finds its libtcl9.0.so only through this.
        ((#:phases phases)
         `(modify-phases ,phases
            (add-before 'build 'let-tclsh-find-libtcl
              (lambda _
                (setenv "LD_LIBRARY_PATH" (getcwd)))))))
      '(#:parallel-build? #f)))
    ;; Without a zlib of the system, Tcl 9 falls back to the zlib of its
    ;; compat directory, whose headers its Makefile then does not find
    ;; ("zlib.h: No such file or directory" in tclEvent.c).
    (inputs (list zlib))))

(define tk-9.0.4
  (package
    (inherit tk-8.6.16)
    (version "9.0.4")
    (source
     (origin
       (inherit (package-source tk-8.6.16))
       (uri (string-append "mirror://sourceforge/tcl/Tcl/"
                           (version-prefix version 3) "/tk"
                           version "-src.tar.gz"))
       (sha256
        (base32 "1d6v069rhz45ax9ngh8r5d6ldiq37l7byv97jp6bbf3yj794d8fp"))))
    (arguments
     (substitute-keyword-arguments (package-arguments tk)
       ((#:phases phases)
        #~(modify-phases #$phases
            ;; The inherited phase names wish8.6.
            (replace 'create-wish-symlink
              (lambda _
                (symlink (string-append #$output "/bin/wish9.0")
                         (string-append #$output "/bin/wish"))))))
       ((#:configure-flags flags)
        #~(cons "--disable-zipfs" #$flags))))
    (inputs (modify-inputs (package-inputs tk)
              (replace "tcl" tcl-9.0.4)
              (prepend zlib)))))

;; tclint and tclfmt, which the server runs for diagnostics and
;; formatting.  tclint pins exact versions of its dependencies; goonix has
;; newer ones, so the pins are relaxed.  tclsp, tclint's own language
;; server, is left out: it needs pygls 1.3 (goonix has 2.0, whose
;; LanguageServer moved), and the server does not use it.
(define tclint
  (package
    (name "tclint")
    (version "0.9.0")
    (source
     (origin
       (method git-fetch)
       (uri (git-reference
             (url "https://github.com/nmoroze/tclint")
             (commit (string-append "v" version))))
       (file-name (git-file-name name version))
       (sha256
        (base32 "0xnp2a8iq7mhr18gvbx9qcjdlzlbi4zz2v35bqs6z0bhlv7gzszr"))))
    (build-system pyproject-build-system)
    (arguments
     (list
      #:tests? #f                       ;they need pytest-lsp
      #:phases
      #~(modify-phases %standard-phases
          (add-after 'unpack 'relax-pins-and-drop-tclsp
            (lambda _
              (setenv "SETUPTOOLS_SCM_PRETEND_VERSION" #$version)
              (substitute* "pyproject.toml"
                (("\"(ply|pathspec|importlib-metadata|voluptuous)==[^\"]*\""
                  _ name)
                 (string-append "\"" name "\""))
                (("^ *\"pygls==.*$") "")
                (("^tclsp = .*$") "")))))))
    (native-inputs (list python-setuptools python-setuptools-scm))
    (propagated-inputs
     (list python-importlib-metadata python-pathspec python-ply
           python-voluptuous))
    (home-page "https://github.com/nmoroze/tclint")
    (synopsis "Linter and formatter for Tcl")
    (description
     "tclint checks Tcl scripts for style and correctness, and tclfmt
formats them.")
    (license license:expat)))

;; nagelfar finds its syntax databases next to its own script, so the script
;; and the databases are installed into one directory, and bin/nagelfar runs
;; the script with tclsh.
(define nagelfar-full
  (package
    (name "nagelfar-full")
    (version "1.3.5")
    (source
     (origin
       (method url-fetch)
       (uri (let ((release (string-delete #\. version)))
              (string-append "mirror://sourceforge/nagelfar/Rel_" release
                             "/nagelfar" release ".tar.gz")))
       (sha256
        (base32 "08svx3n4nqjqjjnlhdyf5f72jnfqfk86b0qicwhf6wsbnc7r5brv"))))
    (build-system copy-build-system)
    (arguments
     (list
      #:phases
      #~(modify-phases %standard-phases
          (replace 'install
            (lambda* (#:key inputs #:allow-other-keys)
              (let ((share (string-append #$output "/share/nagelfar"))
                    (bin (string-append #$output "/bin/nagelfar")))
                (for-each (lambda (file)
                            (install-file file share))
                          (cons "nagelfar.tcl"
                                (filter (lambda (file)
                                          (string=? "." (dirname file)))
                                        (find-files "." "^syntaxdb.*\\.tcl$"))))
                (mkdir-p (dirname bin))
                (call-with-output-file bin
                  (lambda (port)
                    (format port "#!~a~%exec ~s ~s \"$@\"~%"
                            (search-input-file inputs "bin/sh")
                            (search-input-file inputs "bin/tclsh")
                            (string-append share "/nagelfar.tcl"))))
                (chmod bin #o755)))))))
    (inputs (list bash-minimal tcl-8.6.16))
    (home-page "https://nagelfar.sourceforge.net/")
    (synopsis "Static syntax checker for Tcl, with its syntax databases")
    (description
     "Nagelfar reads Tcl scripts and reports syntax errors, unknown commands
and variables, and wrong numbers of arguments.  This package installs the
syntax databases beside the script, where it looks for them.")
    (license license:gpl3+)))

(define* (make-tcl-lsp source version
                       #:key (name "tcl-lsp") (tcl tcl-8.6.16) (tk tk-8.6.16))
  "Return the server built from SOURCE, the Cargo workspace, against TCL and
TK.  build.rs finds Tcl with pkg-config, so the Tcl on PKG_CONFIG_PATH decides
the generation it is built for."
  (package
    (name name)
    (version version)
    (source source)
    (build-system cargo-build-system)
    (arguments
     (list
      #:install-source? #f
      #:cargo-install-paths ''("crates/tcl-lsp" "crates/tcl-cmddb")
      #:modules '((guix build cargo-build-system)
                  (guix build utils)
                  (ice-9 match))
      #:phases
      #~(modify-phases %standard-phases
          (add-before 'check 'set-test-corpora
            (lambda _
              ;; tcllib is valid Tcl by construction, so a parse error the
              ;; corpus test reports is a bug of the parser; Tk's own library
              ;; is the oracle of the option validator.
              (setenv "TCL_LSP_CORPUS"
                      #$(file-append tcllib "/" (tcllib-directory tcllib)))
              (setenv "TCL_LSP_TK_LIBRARY"
                      #$(file-append tk "/" (tk-library-directory tk)))))
          (add-after 'install 'wrap-server
            (lambda* (#:key inputs #:allow-other-keys)
              ;; The Tcl runtime and nagelfar are defaults: a variable that
              ;; the user's environment sets wins.
              (let* ((bin (string-append #$output "/bin"))
                     (server (string-append bin "/tcl-lsp"))
                     (real (string-append bin "/.tcl-lsp-real")))
                (rename-file server real)
                (call-with-output-file server
                  (lambda (port)
                    (format port "#!~a~%" (search-input-file inputs "bin/bash"))
                    (for-each
                     (match-lambda
                       ((variable . value)
                        (format port "export ~a=\"${~a-~a}\"~%"
                                variable variable value)))
                     `(("TCL_LIBRARY"
                        . #$(file-append tcl "/" (tcl-library-directory tcl)))
                       ("TK_LIBRARY"
                        . #$(file-append tk "/" (tk-library-directory tk)))
                       ("TCLLIBPATH"
                        . #$(file-append tcllib "/" (tcllib-directory tcllib)))
                       ("TCL_LSP_TCLSH" . #$(file-append tcl "/bin/tclsh"))
                       ("TCL_LSP_NAGELFAR"
                        . #$(file-append nagelfar-full "/bin/nagelfar"))
                       ("TCL_LSP_NAGELFAR_DB"
                        . #$(file-append nagelfar-full "/share/nagelfar/"
                                         (nagelfar-database tcl)))
                       ("TCL_LSP_TCLINT" . #$(file-append tclint "/bin/tclint"))
                       ("TCL_LSP_TCLFMT" . #$(file-append tclint "/bin/tclfmt"))))
                    (format port "exec -a \"$0\" ~s \"$@\"~%" real)))
                (chmod server #o755)))))))
    (native-inputs (list clang pkg-config tcllib tk))
    ;; The wrapper's bash is the build's own: a bash-minimal of
    ;; (gnu packages bash) here would meet that one in the development
    ;; shell, which takes the inputs of this package, and two variants of
    ;; bash-minimal make the profile fail.
    (inputs (cons* nagelfar-full tcl tk tcllib
                   ;; tcl.pc names zlib in Requires.private, which pkg-config
                   ;; must find.
                   zlib
                   (cargo-inputs 'tcl-lsp #:module '(tcl-lsp crates))))
    (home-page "https://github.com/pillowtrucker/tcl-lsp")
    (synopsis "Language server for Tcl and Tk")
    (description
     "tcl-lsp is a language server for Tcl and Tk.  It parses with Tcl's own
parser, and runs nagelfar for further diagnostics.")
    (license (list license:expat license:asl2.0))))

(define (make-emacs-tcl-lsp source version server)
  "Return the Emacs client from SOURCE, the editors/emacs directory, with the
program of SERVER as its fallback server.  The client still prefers a
tcl-lsp found on exec-path."
  (package
    (name "emacs-tcl-lsp")
    (version version)
    (source source)
    (build-system emacs-build-system)
    (arguments
     (list
      #:tests? #f                       ;the tests are the 'emacs' check
      #:phases
      #~(modify-phases %standard-phases
          (add-after 'unpack 'bundle-server
            (lambda _
              (let ((program #$(file-append server "/bin/tcl-lsp")))
                (substitute* "tcl-lsp.el"
                  (("\\(defconst tcl-lsp-bundled-server-path nil")
                   (string-append "(defconst tcl-lsp-bundled-server-path "
                                  (object->string program))))
                (unless (string-contains
                         (call-with-input-file "tcl-lsp.el"
                           (@ (ice-9 textual-ports) get-string-all))
                         program)
                  (error "tcl-lsp.el has no bundled-server-path to set")))
              ;; The tests drive a real server and are not for users.
              (delete-file "tcl-lsp-tests.el"))))))
    (propagated-inputs (list emacs-lsp-mode))
    (home-page "https://github.com/pillowtrucker/tcl-lsp")
    (synopsis "Emacs client for the tcl-lsp language server")
    (description
     "This package registers tcl-lsp with lsp-mode and eglot for Tcl
buffers.")
    (license (list license:expat license:asl2.0))))

(define* (tcl-lsp-shell-variables #:key (tcl tcl-8.6.16) (tk tk-8.6.16))
  "Return a package that has nothing but search paths: the variables of the
Nix development shell, relative to the profile, so that `guix shell' and
`guix shell --search-paths' both set them."
  (package
    (name "tcl-lsp-shell-variables")
    (version "0")
    (source #f)
    (build-system trivial-build-system)
    (arguments (list #:builder #~(mkdir #$output)))
    (native-search-paths
     (list
      ;; bindgen loads libclang, which the profile has from clang.
      (search-path-specification
       (variable "LIBCLANG_PATH")
       (separator #f)
       (files '("lib")))
      (search-path-specification
       (variable "TCL_LIBRARY")
       (separator #f)
       (files (list (tcl-library-directory tcl))))
      (search-path-specification
       (variable "TK_LIBRARY")
       (separator #f)
       (files (list (tk-library-directory tk))))
      (search-path-specification
       (variable "TCL_LSP_NAGELFAR")
       (separator #f)
       (file-type 'regular)
       (files '("bin/nagelfar")))
      (search-path-specification
       (variable "TCL_LSP_NAGELFAR_DB")
       (separator #f)
       (file-type 'regular)
       (files (list (string-append "share/nagelfar/"
                                   (nagelfar-database tcl)))))
      (search-path-specification
       (variable "TCL_LSP_TCLINT")
       (separator #f)
       (file-type 'regular)
       (files '("bin/tclint")))
      (search-path-specification
       (variable "TCL_LSP_TCLFMT")
       (separator #f)
       (file-type 'regular)
       (files '("bin/tclfmt")))
      ;; The corpus of the parser tests.
      (search-path-specification
       (variable "TCL_LSP_CORPUS")
       (separator #f)
       (files (list (tcllib-directory tcllib))))))
    (home-page "https://github.com/pillowtrucker/tcl-lsp")
    (synopsis "Variables of the tcl-lsp development shell")
    (description "This package sets the variables of the tcl-lsp development
shell through its search paths.")
    (license (list license:expat license:asl2.0))))
