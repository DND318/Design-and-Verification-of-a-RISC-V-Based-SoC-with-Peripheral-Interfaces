// APB packet: request from the stimulus, response from the driver, observation from the monitor
typedef enum int {APB_XFER, APB_IDLE, APB_SETUP_ONLY} apb_kind_e;

class apb_packet;
  // request
  apb_kind_e        kind = APB_XFER;
  rand bit          write;
  rand bit [11:0]   addr;
  rand bit [31:0]   data;
  rand bit [3:0]    strb;
  rand int unsigned gap;
  int unsigned      n_idle;
  bit               b2b;
  bit               pre_post;
  bit [31:0]        pre_data;
  bit [31:0]        post_data;
  bit [11:0]        addr_list[$];

  // response / observation
  bit [31:0]        rdata;
  bit               pready;
  bit               pslverr;
  longint unsigned  cyc_sample;
  longint unsigned  cyc_end;
  longint unsigned  edge_no;
  bit               rst_n;
  bit               xfer;
  bit [7:0]         irq;

  // constraints (address picked from addr_list in pre_randomize)
  bit               use_list;
  bit [11:0]        sel_addr;
  function void pre_randomize();
    use_list = (addr_list.size() > 0);
    if (use_list) sel_addr = addr_list[$urandom_range(addr_list.size() - 1)];
  endfunction
  constraint c_addr { use_list -> addr == sel_addr; }
  constraint c_strb { strb dist {4'hF := 6, [4'h0:4'hE] :/ 4}; }
  constraint c_gap  { gap dist {0 := 5, [1:3] :/ 4, [4:20] :/ 1}; }

`ifdef VERILATOR
  // Constraints are ignored by Verilator: same rules by hand
  function void post_randomize();
    write = 1'($urandom_range(1));
    data  = $urandom;
    if (addr_list.size() > 0) addr = addr_list[$urandom_range(addr_list.size() - 1)];
    strb = ($urandom_range(9) < 6) ? 4'hF : 4'($urandom_range(14));
    case ($urandom_range(9))
      0, 1, 2, 3, 4: gap = 0;
      5, 6, 7, 8:    gap = $urandom_range(3, 1);
      default:       gap = $urandom_range(20, 4);
    endcase
  endfunction
`endif

  function string sprint();
    case (kind)
      APB_IDLE:       return $sformatf("idle %0d clocks", n_idle);
      APB_SETUP_ONLY: return $sformatf("SETUP only %s addr=%h", write ? "write" : "read", addr);
      default:        return write ? $sformatf("write addr=%h data=%h strb=%b", addr, data, strb)
                                   : $sformatf("read  addr=%h data=%h", addr, rdata);
    endcase
  endfunction

  function void display(string comp);
    $display("%0t: [%s] %s", $time, comp, sprint());
  endfunction
endclass
