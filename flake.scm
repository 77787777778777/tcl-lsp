;; The goonix flake of tcl-lsp, beside the Nix flake.  Packages and checks
;; are built from this tree; the definitions are in guix/tcl-lsp, the Rust
;; crates in guix/tcl-lsp/crates.scm (regenerated from Cargo.lock, see
;; there).
;;
;;   guix build .#default            the server, against Tcl/Tk 8.6
;;   guix build .#emacs-tcl-lsp      the Emacs client, with the server's path
;;   guix flake check                build, clippy, rustfmt, tests, e2e, Emacs
;;   guix shell                      the development shell
;;   guix run .#regen-cmddb          refresh crates/tcl-analysis/data/tcl86.json
;;
;; Tcl/Tk 8.6.16 and 9.0.4 and tclint are packages of guix/tcl-lsp; goonix
;; has no cargo-watch.
(flake
 (format 1)
 (description "tcl-lsp, a language server for Tcl and Tk")
 (modules "guix")
 (inputs)
 (outputs
  (lambda (in)
    (use-modules (guix packages)
                 (guix gexp)
                 (guix profiles)
                 (guix utils)
                 (ice-9 regex)
                 (ice-9 textual-ports)
                 (gnu packages base)
                 (gnu packages bash)
                 (gnu packages commencement)
                 (gnu packages compression)
                 (gnu packages emacs)
                 (gnu packages emacs-xyz)
                 (gnu packages nss)
                 (gnu packages rust)
                 (gnu packages tcl)
                 (tcl-lsp packages))

    ;; The version of the workspace, as the Nix flake reads it.
    (define version
      (let ((match (string-match "\\[workspace\\.package\\][^[]*\nversion = \"([^\"]+)\""
                                 (call-with-input-file (self-file in "Cargo.toml")
                                   get-string-all))))
        (match:substring match 1)))

    ;; Only what the build reads: a change elsewhere in the tree rebuilds
    ;; nothing.
    (define rust-source
      (local-file (source-set in "Cargo.toml" "Cargo.lock" "clippy.toml"
                              "rustfmt.toml" "crates")
                  "tcl-lsp-source" #:recursive? #t))

    ;; Run COMMAND with its output and errors in the file LOG, in a build;
    ;; return its exit status.
    (define run-logged
      #~(lambda (log . command)
          (status:exit-val
           (apply system* #$(file-append bash-minimal "/bin/bash") "-c"
                  "\"$@\" >\"$0\" 2>&1" log command))))

    (define tcl-lsp (make-tcl-lsp rust-source version))

    (define tcl-lsp-tcl9
      (make-tcl-lsp rust-source version #:name "tcl-lsp-tcl9"
                    #:tcl tcl-9.0.4 #:tk tk-9.0.4))

    (define emacs-tcl-lsp
      (make-emacs-tcl-lsp (local-file (self-file in "editors/emacs")
                                      "tcl-lsp-emacs" #:recursive? #t)
                          version tcl-lsp))

    ;; A variant of the server's build that runs one cargo command in place
    ;; of the build and installs nothing.
    (define (cargo-check name tools command)
      (package
        (inherit tcl-lsp)
        (name name)
        (arguments
         (substitute-keyword-arguments (package-arguments tcl-lsp)
           ((#:phases phases)
            #~(modify-phases #$phases
                (replace 'build
                  (lambda _ (apply invoke '#$command)))
                (delete 'check)
                (delete 'wrap-server)
                (replace 'install
                  (lambda _ (mkdir #$output)))))))
        (native-inputs
         (modify-inputs (package-native-inputs tcl-lsp)
           (prepend tools)))))

    (define clippy
      (cargo-check "tcl-lsp-clippy" (list rust "tools")
                   '("cargo" "clippy" "--offline" "--workspace"
                     "--all-targets" "--" "-D" "warnings")))

    (define fmt
      (computed-file "tcl-lsp-fmt"
        (with-imported-modules '((guix build utils))
          #~(begin
              (use-modules (guix build utils))
              (setenv "HOME" (getcwd))
              (setenv "PATH" (string-append #$rust "/bin:"
                                            #$rust:cargo "/bin:"
                                            #$rust:tools "/bin"))
              (copy-recursively #$rust-source "src")
              (for-each make-file-writable (find-files "src"))
              (with-directory-excursion "src"
                (invoke "cargo" "fmt" "--all" "--check"))
              (mkdir #$output)))))

    (define cmddb86
      (computed-file "tcl-cmddb-8.6"
        (with-imported-modules '((guix build utils))
          #~(begin
              (use-modules (guix build utils))
              (setenv "PATH" #$(file-append gzip "/bin"))
              (mkdir #$output)
              (invoke #$(file-append tcl-lsp "/bin/tcl-cmddb")
                      "--version" "8.6"
                      "--tcl-man" #$(file-append tcl-8.6.16 "/share/man/mann")
                      "--tk-man" #$(file-append tk-8.6.16 "/share/man/mann")
                      "--out" (string-append #$output "/tcl86.json"))))))

    (define cmddb90
      (computed-file "tcl-cmddb-9.0"
        (with-imported-modules '((guix build utils))
          #~(begin
              (use-modules (guix build utils))
              (setenv "PATH" #$(file-append gzip "/bin"))
              (mkdir #$output)
              (invoke #$(file-append tcl-lsp "/bin/tcl-cmddb")
                      "--version" "9.0"
                      "--tcl-man" #$(file-append tcl-9.0.4 "/share/man/mann")
                      "--tk-man" #$(file-append tk-9.0.4 "/share/man/mann")
                      "--out" (string-append #$output "/tcl90.json"))))))

    ;; The committed command database must be what the man pages of the
    ;; pinned Tcl/Tk say.
    (define cmddb-current
      (computed-file "tcl-cmddb-current"
        (with-imported-modules '((guix build utils))
          #~(begin
              (use-modules (guix build utils))
              (unless (zero? (system* #$(file-append diffutils "/bin/cmp") "-s"
                                      #$(file-append cmddb86 "/tcl86.json")
                                      #$(local-file
                                         (self-file in "crates/tcl-analysis/data/tcl86.json")
                                         "tcl86.json")))
                (error "crates/tcl-analysis/data/tcl86.json is stale; \
run: guix run .#regen-cmddb"))
              (unless (zero? (system* #$(file-append diffutils "/bin/cmp") "-s"
                                      #$(file-append cmddb90 "/tcl90.json")
                                      #$(local-file
                                         (self-file in "crates/tcl-analysis/data/tcl90.json")
                                         "tcl90.json")))
                (error "crates/tcl-analysis/data/tcl90.json is stale; \
run: guix run .#regen-cmddb"))
              (mkdir #$output)))))

    (define regen-cmddb
      (program-file "regen-cmddb"
        (with-imported-modules '((guix build utils))
          #~(begin
              (use-modules (guix build utils))
              (let* ((arguments (cdr (command-line)))
                     (directory (if (pair? arguments)
                                    (car arguments)
                                    "crates/tcl-analysis/data"))
                     (files `((#$(file-append cmddb86 "/tcl86.json")
                               . ,(string-append directory "/tcl86.json"))
                              (#$(file-append cmddb90 "/tcl90.json")
                               . ,(string-append directory "/tcl90.json")))))
                (mkdir-p directory)
                (for-each (lambda (pair)
                            (when (file-exists? (cdr pair))
                              (delete-file (cdr pair)))
                            (copy-file (car pair) (cdr pair))
                            (chmod (cdr pair) #o644)
                            (format #t "refreshed ~a~%" (cdr pair)))
                          files))))))

    ;; Drives the real binary over stdio JSON-RPC, the way an editor does.
    (define e2e
      (computed-file "tcl-lsp-e2e"
        (with-imported-modules '((guix build utils))
          #~(begin
              (use-modules (guix build utils) (ice-9 textual-ports))
              (setenv "HOME" (getcwd))
              ;; The wrapper has these as defaults; setting them makes the
              ;; check fail if the nagelfar path regresses.
              (setenv "TCL_LSP_NAGELFAR"
                      #$(file-append nagelfar-full "/bin/nagelfar"))
              (setenv "TCL_LSP_NAGELFAR_DB"
                      #$(file-append nagelfar-full
                                     "/share/nagelfar/syntaxdb86.tcl"))
              (setenv "TCL_LSP_TCLINT" #$(file-append tclint "/bin/tclint"))
              (setenv "TCL_LSP_TCLFMT" #$(file-append tclint "/bin/tclfmt"))
              (#$run-logged "result.log"
                            #$(file-append tcl-8.6.16 "/bin/tclsh")
                            #$(local-file (self-file in "tests/lsp_smoke.tcl"))
                            #$(file-append tcl-lsp "/bin/tcl-lsp"))
              (let ((log (call-with-input-file "result.log" get-string-all)))
                (display log)
                (unless (and (string-contains log "ALL CHECKS PASSED")
                             (string-contains log "nagelfar diagnostics surface"))
                  (error "the end-to-end check failed")))
              (mkdir #$output)))))

    ;; The Emacs client: byte-compiled with warnings as errors, checkdoc'd,
    ;; and driven against the real server, with lsp-mode present so that its
    ;; half of the tests runs.
    (define emacs-check
      (let ((libraries (profile
                        (content (packages->manifest
                                  (list emacs-lsp-mode emacs-lsp-ui)))
                        (hooks '())
                        (locales? #f))))
        (computed-file "tcl-lsp-emacs-check"
          (with-imported-modules '((guix build utils))
            #~(begin
                (use-modules (guix build utils) (ice-9 regex)
                             (ice-9 textual-ports) (srfi srfi-1))
                (setenv "HOME" (getcwd))
                ;; The tests look for sh, as an executable that is not the
                ;; server.
                (setenv "PATH" (string-append #$tcl-lsp "/bin:"
                                              #$emacs-no-x "/bin:"
                                              #$bash-minimal "/bin:"
                                              #$coreutils "/bin"))
                (for-each (lambda (file)
                            (copy-file file (basename file))
                            (make-file-writable (basename file)))
                          (find-files #$(local-file (self-file in "editors/emacs")
                                                    "tcl-lsp-emacs"
                                                    #:recursive? #t)
                                      "\\.el$"))
                (define load-path
                  (append-map (lambda (directory) (list "-L" directory))
                              (cons "."
                                    (find-files
                                     (string-append #$libraries
                                                    "/share/emacs/site-lisp")
                                     (lambda (file stat)
                                       (eq? 'directory (stat:type stat)))
                                     #:directories? #t
                                     #:stat stat))))
                (define (run-emacs . arguments)
                  (apply invoke "emacs" "-Q" "--batch"
                         (append load-path arguments)))
                (display "--- byte-compile (warnings are errors) ---\n")
                (run-emacs "--eval" "(setq byte-compile-error-on-warn t)"
                           "-f" "batch-byte-compile" "tcl-lsp.el")
                (display "--- checkdoc ---\n")
                ;; checkdoc-file reports through 'warn' and still exits 0,
                ;; so the flag it sets is what is tested.
                (run-emacs "--eval" "(progn
                  (require 'checkdoc)
                  (checkdoc-file \"tcl-lsp.el\")
                  (checkdoc-file \"tcl-lsp-tests.el\")
                  (when checkdoc-pending-errors (kill-emacs 1)))")
                (display "--- ert ---\n")
                (let* ((status (apply #$run-logged "ert.log" "emacs" "-Q" "--batch"
                                      (append load-path
                                              '("-l" "tcl-lsp-tests.el"
                                                "-f" "ert-run-tests-batch-and-exit"))))
                       (log (call-with-input-file "ert.log" get-string-all)))
                  (display log)
                  (unless (and (zero? status)
                               (string-contains log " 0 unexpected"))
                    (error "the Emacs tests failed"))
                  ;; A skipped integration test would hide a broken client.
                  (when (string-match "SKIPPED +tcl-lsp-test-(server-starts|lsp-client)"
                                      log)
                    (error "a test that must run was skipped")))
                (mkdir #$output))))))

    ;; nagelfar is useless without its databases.
    (define nagelfar-usable
      (computed-file "nagelfar-usable"
        (with-imported-modules '((guix build utils))
          #~(begin
              (use-modules (guix build utils) (ice-9 textual-ports))
              (call-with-output-file "bad.tcl"
                (lambda (port)
                  (display "proc greet {name} {\n  puts \"hi $nam\"\n}\n" port)))
              (#$run-logged "report"
                            #$(file-append nagelfar-full "/bin/nagelfar")
                            "bad.tcl")
              (let ((report (call-with-input-file "report" get-string-all)))
                (display report)
                (when (string-contains report "No syntax database")
                  (error "nagelfar cannot find its syntax database"))
                (unless (string-contains report "Unknown variable")
                  (error "nagelfar did not report the expected diagnostic")))
              (mkdir #$output)))))

    (define server-app
      (program-file "tcl-lsp"
        #~(apply execl #$(file-append tcl-lsp "/bin/tcl-lsp")
                 "tcl-lsp" (cdr (command-line)))))

    `((packages
       (default . ,tcl-lsp)
       (tcl-lsp . ,tcl-lsp)
       (tcl-lsp-tcl9 . ,tcl-lsp-tcl9)
       (cmddb86 . ,cmddb86)
       (cmddb90 . ,cmddb90)
       (tclint . ,tclint)
       (emacs-tcl-lsp . ,emacs-tcl-lsp)
       (nagelfar-full . ,nagelfar-full))
      (apps
       (default . ,server-app)
       (regen-cmddb . ,regen-cmddb))
      (shells
       (default
        . ,(shell
            (inputs-from (list tcl-lsp))
            (packages
             (list (list rust "tools")      ;rustfmt, clippy, rust-analyzer
                   (list rust "rust-src")
                   ;; rustc links through cc.
                   gcc-toolchain
                   ;; The built server, so that an editor opening this tree
                   ;; finds tcl-lsp on PATH the way a user's would.  It is a
                   ;; build of the tree, not what cargo builds in target/:
                   ;; point the editor at target/debug/tcl-lsp while hacking.
                   tcl-lsp
                   tcl-8.6.16 tk-8.6.16 tcllib nagelfar-full tclint
                   ;; CARGO_HTTP_CAINFO, so that cargo can fetch crates
                   ;; where the system has no certificates of its own.
                   nss-certs
                   (tcl-lsp-shell-variables))))))
      (checks
       (build . ,tcl-lsp)
       (build-tcl9 . ,tcl-lsp-tcl9)
       (clippy . ,clippy)
       (fmt . ,fmt)
       (e2e . ,e2e)
       (cmddb-current . ,cmddb-current)
       (emacs . ,emacs-check)
       (nagelfar-usable . ,nagelfar-usable))))))
