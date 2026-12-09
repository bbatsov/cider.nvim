# The hero: connect, evaluate from the source buffer, look something up,
# then type in the REPL.

Wait /\$ $/
Type "nvim src/bakery/orders.clj"
Enter
Sleep 1.5
Type ":CiderConnect"
Sleep 0.6
Enter
Wait /Connected to/
Sleep 1.5

# Back to the code, and load it.
Escape
Ctrl+W
Type "k"
Sleep 0.6
Type ",eb"
Wait /Loading orders.clj/
Sleep 1.2

# The forms in the comment, one at a time. The result shows up next to the
# code, and what gets printed goes to the REPL.
Type "21G"
Sleep 0.8
Type ",er"
Wait /8\.2/
Sleep 2
Type "j"
Sleep 0.4
Type ",er"
Wait /baguette/
Sleep 2

# The docs of the function under the cursor.
Type "12Gfr"
Sleep 0.6
Type "K"
Sleep 3
Type "0"
Sleep 0.4

# The REPL, in the namespace of the file. Enter starts a new line until
# the form is complete, and completion comes from the REPL.
Type ",sn"
Sleep 0.4
Type ",z"
Sleep 1
Type "(defn discount [order]"
Enter
Type "(* 0.9 (tot"
Sleep 1.5
Ctrl+N
Sleep 0.8
Ctrl+Y
Type " order)))"
Sleep 1
Enter
Wait /discount/
Sleep 0.8
Type "(discount {:eclair 10})"
Sleep 0.6
Enter
Wait /28\.8/
Sleep 3
