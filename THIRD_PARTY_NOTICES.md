# Third-party notices

The tables, the rules of a save and the order of its conflicts (`store.jac`, `impl/store.impl.jac`) are
adapted from the `sqlite` plugin of [neojac](https://github.com/jaseci-labs/neojac), under this license:

`pgaccountbook/` is a copy of neojac's `accountbook` library (libraries/accountbook at commit 892d243, released in
0.5.8), renamed, because a plugin outside neojac's tree can't declare a library neojac ships
([neojac#149](https://github.com/jaseci-labs/neojac/issues/149)). It goes once that is possible. How `pgschedule`
keeps time and runs a turn (`keep_time`, `turn_of`, `run_once`) is adapted from neojac's `loop_schedule` plugin. All
are under this license:

```text
MIT License

Copyright (c) 2026 Jason Mars

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
