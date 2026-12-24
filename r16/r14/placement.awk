# The CLI prints a VPP thread number and the zero-based VPP worker name.
{ sub(/\r$/, "") }
$1 == "Thread" { worker = $3 }
$1 == "eth4" || $1 == "eth5" {
    wanted = ($1 == "eth4" ? "(vpp_wk_2):" : "(vpp_wk_0):")
    if (worker != wanted || $2 != "queue" || $3 !~ /^[0-3]$/ || seen[$1,$3]++)
        bad = 1
    count++
}
END {
    if (bad || count != 8) {
        print "Expected eth4 queues 0-3 on worker 2 and eth5 queues 0-3 on worker 0" > "/dev/stderr"
        exit 1
    }
}
