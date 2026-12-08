savedcmd_mrr_rt8555.mod := printf '%s\n'   mrr_rt8555.o | awk '!x[$$0]++ { print("./"$$0) }' > mrr_rt8555.mod
