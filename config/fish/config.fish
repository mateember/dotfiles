

#set -x QT_AUTO_SCREEN_SCALE_FACTOR 2

set fish_greeting

starship init fish | source
zoxide init fish | source
direnv hook fish | source

# Added by LM Studio CLI (lms)
set -gx PATH $PATH /home/mate/.lmstudio/bin
# End of LM Studio CLI section


 if test "$TERM_PROGRAM" = "kiro-cli"
        . (kiro --locate-shell-integration-path fish)
 end


# Added by Antigravity CLI installer
set -gx PATH "/home/mate/.local/bin" $PATH
