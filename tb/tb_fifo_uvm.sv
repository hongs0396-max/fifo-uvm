`include "uvm_macros.svh"
import uvm_pkg::*;

// ---------------- interface ----------------
interface fifo_if(input logic clk);
    logic       reset;
    logic       push, pop;
    logic [7:0] wdata;
    logic [7:0] rdata;
    logic       full, empty;


    clocking mon_cb @(posedge clk);
        default input #1step;
        input reset, push, pop, wdata, rdata, full, empty;
    endclocking
endinterface

// ---------------- seq item ----------------
class fifo_seq_item extends uvm_sequence_item;

    rand logic       push;
    rand logic       pop;
    rand logic [7:0] wdata;
         logic [7:0] rdata;
         logic       full, empty;


    constraint c_op { push dist {0:=1, 1:=2}; pop dist {0:=1, 1:=2}; }

    `uvm_object_utils_begin(fifo_seq_item)
        `uvm_field_int(push,  UVM_DEFAULT)
        `uvm_field_int(pop,   UVM_DEFAULT)
        `uvm_field_int(wdata, UVM_DEFAULT)
        `uvm_field_int(rdata, UVM_DEFAULT)
        `uvm_field_int(full,  UVM_DEFAULT)
        `uvm_field_int(empty, UVM_DEFAULT)
    `uvm_object_utils_end

    function new(string name = "fifo_seq_item");
        super.new(name);
    endfunction

    function string c2string(string name);
        return $sformatf("[%s] push=%0d pop=%0d wdata=%0h rdata=%0h full=%0d empty=%0d",
                         name, push, pop, wdata, rdata, full, empty);
    endfunction
endclass

// ---------------- sequences ----------------
class fifo_rand_seq extends uvm_sequence#(fifo_seq_item);
    `uvm_object_utils(fifo_rand_seq)
    fifo_seq_item f_item;
    int unsigned  n = 300;

    function new(string name = "fifo_rand_seq");
        super.new(name);
    endfunction

    virtual task body();
        repeat (n) begin
            f_item = fifo_seq_item::type_id::create("f_item");
            start_item(f_item);
            if (!f_item.randomize())
                `uvm_fatal("SEQ", "randomize fail")
            finish_item(f_item);
        end
    endtask
endclass


class fifo_fill_seq extends uvm_sequence#(fifo_seq_item);
    `uvm_object_utils(fifo_fill_seq)
    fifo_seq_item f_item;
    int unsigned  n = 8;

    function new(string name = "fifo_fill_seq");
        super.new(name);
    endfunction

    virtual task body();
        repeat (n) begin
            f_item = fifo_seq_item::type_id::create("f_item");
            start_item(f_item);
            if (!f_item.randomize() with { push == 1; pop == 0; })
                `uvm_fatal("SEQ", "randomize fail")
            finish_item(f_item);
        end
    endtask
endclass


class fifo_drain_seq extends uvm_sequence#(fifo_seq_item);
    `uvm_object_utils(fifo_drain_seq)
    fifo_seq_item f_item;
    int unsigned  n = 8;

    function new(string name = "fifo_drain_seq");
        super.new(name);
    endfunction

    virtual task body();
        repeat (n) begin
            f_item = fifo_seq_item::type_id::create("f_item");
            start_item(f_item);
            if (!f_item.randomize() with { push == 0; pop == 1; })
                `uvm_fatal("SEQ", "randomize fail")
            finish_item(f_item);
        end
    endtask
endclass

// ---------------- driver ----------------
class fifo_driver extends uvm_driver#(fifo_seq_item);
    `uvm_component_utils(fifo_driver)
    fifo_seq_item   f_item;
    virtual fifo_if f_if;

    function new(string name = "fifo_drv", uvm_component c = null);
        super.new(name, c);
    endfunction

    virtual function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual fifo_if)::get(this, "", "f_if", f_if))
            `uvm_fatal("DRV", "can't access virtual interface")
    endfunction

    virtual task run_phase(uvm_phase phase);
        super.run_phase(phase);

       
        f_if.reset <= 1'b1;
        f_if.push  <= 1'b0;
        f_if.pop   <= 1'b0;
        f_if.wdata <= 8'h00;
        repeat (3) @(negedge f_if.clk);
        f_if.reset <= 1'b0;

        forever begin
            seq_item_port.get_next_item(f_item);
            @(negedge f_if.clk);
            f_if.push  <= f_item.push;
            f_if.pop   <= f_item.pop;
            f_if.wdata <= f_item.wdata;
            seq_item_port.item_done();
        end
    endtask
endclass

// ---------------- monitor ----------------
class fifo_monitor extends uvm_monitor;
    `uvm_component_utils(fifo_monitor)
    uvm_analysis_port#(fifo_seq_item) send;
    virtual fifo_if f_if;
    fifo_seq_item   f_item;

    function new(string name = "fifo_mon", uvm_component c = null);
        super.new(name, c);
    endfunction

    virtual function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual fifo_if)::get(this, "", "f_if", f_if))
            `uvm_fatal("MON", "can't access virtual interface")
        send = new("send", this);
    endfunction

    virtual task run_phase(uvm_phase phase);
        super.run_phase(phase);
        forever begin
            @(f_if.mon_cb);
            if (f_if.mon_cb.reset) continue;   

            f_item = fifo_seq_item::type_id::create("f_item");
            f_item.push  = f_if.mon_cb.push;
            f_item.pop   = f_if.mon_cb.pop;
            f_item.wdata = f_if.mon_cb.wdata;
            f_item.rdata = f_if.mon_cb.rdata;  
            f_item.full  = f_if.mon_cb.full;
            f_item.empty = f_if.mon_cb.empty;

            send.write(f_item);
        end
    endtask
endclass

// ---------------- agent ----------------
class fifo_agent extends uvm_agent;
    `uvm_component_utils(fifo_agent)

    fifo_driver                   fifo_drv;
    fifo_monitor                  fifo_mon;
    uvm_sequencer#(fifo_seq_item) fifo_sqr;

    function new(string name = "fifo_agt", uvm_component c = null);
        super.new(name, c);
    endfunction

    virtual function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        fifo_drv = fifo_driver::type_id::create("drv", this);
        fifo_mon = fifo_monitor::type_id::create("mon", this);
        fifo_sqr = uvm_sequencer#(fifo_seq_item)::type_id::create("sqr", this);
    endfunction

    virtual function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        fifo_drv.seq_item_port.connect(fifo_sqr.seq_item_export);
    endfunction
endclass

// ---------------- scoreboard ----------------
class fifo_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(fifo_scoreboard)
    uvm_analysis_imp#(fifo_seq_item, fifo_scoreboard) recv;

    localparam int DEPTH = 4;      // 2**ADDR_WIDTH
    logic [7:0] ref_q[$];          // reference model

    int pass_cnt = 0, fail_cnt = 0;

    function new(string name = "fifo_scb", uvm_component p = null);
        super.new(name, p);
    endfunction

    virtual function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        recv = new("recv", this);
    endfunction

    virtual function void write(fifo_seq_item item);
        bit exp_full, exp_empty;
        logic [7:0] exp_rdata;

        exp_empty = (ref_q.size() == 0);
        exp_full  = (ref_q.size() == DEPTH);


        if (item.empty !== exp_empty) begin
            `uvm_error("SCB", $sformatf("empty mismatch : DUT=%0d EXP=%0d (cnt=%0d)",
                                        item.empty, exp_empty, ref_q.size()))
            fail_cnt++;
        end else pass_cnt++;

        if (item.full !== exp_full) begin
            `uvm_error("SCB", $sformatf("full mismatch : DUT=%0d EXP=%0d (cnt=%0d)",
                                        item.full, exp_full, ref_q.size()))
            fail_cnt++;
        end else pass_cnt++;

   
        if (item.pop && !exp_empty) begin
            exp_rdata = ref_q[0];
            if (item.rdata !== exp_rdata) begin
                `uvm_error("SCB", $sformatf("rdata mismatch : DUT=%0h EXP=%0h",
                                            item.rdata, exp_rdata))
                fail_cnt++;
            end else begin
                `uvm_info("SCB", $sformatf("POP  ok : %0h", item.rdata), UVM_HIGH)
                pass_cnt++;
            end
        end


        case ({item.push, item.pop})
            2'b10 : if (!exp_full)  ref_q.push_back(item.wdata);   // ignore when full
            2'b01 : if (!exp_empty) void'(ref_q.pop_front());      // ignore when empty
            2'b11 : begin
                        if (exp_full)       void'(ref_q.pop_front());        // full: pop only
                        else if (exp_empty) ref_q.push_back(item.wdata);     // empty: push only
                        else begin
                            void'(ref_q.pop_front());
                            ref_q.push_back(item.wdata);
                        end
                    end
            default : ;
        endcase
    endfunction

    virtual function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        `uvm_info("SCB", $sformatf("\n**** pass = %0d / fail = %0d ****",
                                   pass_cnt, fail_cnt), UVM_NONE)
    endfunction
endclass

// ---------------- coverage ----------------
class fifo_coverage extends uvm_subscriber#(fifo_seq_item);
    `uvm_component_utils(fifo_coverage)
    fifo_seq_item f_item;

    covergroup fifo_cg;
        option.per_instance = 1;

        cp_push  : coverpoint f_item.push  { bins lo = {0}; bins hi = {1}; }
        cp_pop   : coverpoint f_item.pop   { bins lo = {0}; bins hi = {1}; }
        cp_full  : coverpoint f_item.full  { bins lo = {0}; bins hi = {1}; }
        cp_empty : coverpoint f_item.empty { bins lo = {0}; bins hi = {1}; }

    
        cx_op : cross cp_push, cp_pop;

  
        cx_push_full  : cross cp_push, cp_full  { ignore_bins n = binsof(cp_push.lo); }
        cx_pop_empty  : cross cp_pop,  cp_empty { ignore_bins n = binsof(cp_pop.lo);  }
        cx_op_full    : cross cp_push, cp_pop, cp_full;
        cx_op_empty   : cross cp_push, cp_pop, cp_empty;
    endgroup

    function new(string name, uvm_component c = null);
        super.new(name, c);
        fifo_cg = new();
    endfunction

    virtual function void write(fifo_seq_item t);
        f_item = t;
        fifo_cg.sample();
    endfunction

    virtual function void report_phase(uvm_phase phase);
        `uvm_info("COV", $sformatf("\n** Overall  = %.1f%%", fifo_cg.get_coverage()), UVM_NONE)
        `uvm_info("COV", $sformatf("** op cross  = %.1f%%", fifo_cg.cx_op.get_coverage()), UVM_NONE)
        `uvm_info("COV", $sformatf("** push@full = %.1f%%", fifo_cg.cx_push_full.get_coverage()), UVM_NONE)
        `uvm_info("COV", $sformatf("** pop@empty = %.1f%%", fifo_cg.cx_pop_empty.get_coverage()), UVM_NONE)
    endfunction
endclass

// ---------------- environment ----------------
class fifo_environment extends uvm_env;
    `uvm_component_utils(fifo_environment)
    fifo_agent      fifo_agt;
    fifo_scoreboard fifo_scb;
    fifo_coverage   fifo_cov;

    function new(string name = "fifo_env", uvm_component p = null);
        super.new(name, p);
    endfunction

    virtual function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        fifo_agt = fifo_agent::type_id::create("agt", this);
        fifo_scb = fifo_scoreboard::type_id::create("scb", this);
        fifo_cov = fifo_coverage::type_id::create("cov", this);
    endfunction

    virtual function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        fifo_agt.fifo_mon.send.connect(fifo_scb.recv);
        fifo_agt.fifo_mon.send.connect(fifo_cov.analysis_export);
    endfunction
endclass

// ---------------- test ----------------
class fifo_test extends uvm_test;
    `uvm_component_utils(fifo_test)

    fifo_environment fifo_env;
    fifo_fill_seq    fill_seq;
    fifo_drain_seq   drain_seq;
    fifo_rand_seq    rand_seq;

    function new(string name = "fifo_test", uvm_component c = null);
        super.new(name, c);
    endfunction

    virtual function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        fifo_env  = fifo_environment::type_id::create("env", this);
        fill_seq  = fifo_fill_seq::type_id::create("fill_seq");
        drain_seq = fifo_drain_seq::type_id::create("drain_seq");
        rand_seq  = fifo_rand_seq::type_id::create("rand_seq");
    endfunction

    virtual task run_phase(uvm_phase phase);
        super.run_phase(phase);
        phase.raise_objection(this);
            fill_seq.start (fifo_env.fifo_agt.fifo_sqr);   // overflow
            drain_seq.start(fifo_env.fifo_agt.fifo_sqr);   // underflow
            rand_seq.start (fifo_env.fifo_agt.fifo_sqr);   // random
        phase.drop_objection(this);
    endtask
endclass

// ---------------- top TB ----------------
module tb_fifo_uvm();
    logic clk = 0;
    always #5 clk = ~clk;

    fifo_if f_if(clk);

    fifo #(.WIDTH(2)) dut (
        .clk   (clk),
        .reset (f_if.reset),
        .push  (f_if.push),
        .pop   (f_if.pop),
        .wdata (f_if.wdata),
        .rdata (f_if.rdata),
        .full  (f_if.full),
        .empty (f_if.empty)
    );

    initial begin
        $fsdbDumpfile("wave.fsdb");
        $fsdbDumpvars(0, tb_fifo_uvm);
    end

    initial begin
        uvm_config_db#(virtual fifo_if)::set(null, "*", "f_if", f_if);
        run_test("fifo_test");
    end
endmodule
