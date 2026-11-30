`timescale 1ns / 1ps

module tb_riscv_tests #(
    parameter BP_ENABLE = 1,
    parameter MEM_WORDS = 524288
);
    localparam [31:0] BASE = 32'h80000000;
    localparam [31:0] LAST = BASE + (MEM_WORDS * 4);

    reg clk = 0;
    always #5 clk = ~clk;
    reg rst = 1;

    wire imem_en;
    wire [31:0] imem_addr;
    reg [31:0] imem_rdata = 0;

    wire dmem_req_valid, dmem_req_ready, dmem_req_write, dmem_resp_ready;
    wire [31:0] dmem_req_addr, dmem_req_wdata;
    wire [3:0] dmem_req_wstrb;
    reg dmem_resp_valid = 0;
    reg [31:0] dmem_resp_rdata = 0;

    wire instr_access_fault, instr_addr_fault;
    wire data_misaligned, data_access_fault;

    reg [31:0] memory [0:MEM_WORDS-1];
    reg [8*1024-1:0] hex_file;
    integer max_cycles = 100000;
    integer cycles = 0;
    integer commits = 0;
    integer branches = 0;
    integer branch_taken = 0;
    integer branch_pred_taken = 0;
    integer branch_mispredicts = 0;
    integer i, lane;
    reg dmem_pending = 0;
    reg exit_pending = 0;
    reg [31:0] exit_code = 0;
    reg [31:0] tohost_addr;

    assign dmem_req_ready = !rst && !dmem_pending;

    cpu_top #(
        .RESET_PC(BASE),
        .BP_ENABLE(BP_ENABLE)
    ) dut (
        .clk(clk), .rst(rst),
        .imem_en(imem_en), .imem_addr(imem_addr),
        .imem_rdata(imem_rdata),
        .dmem_req_valid(dmem_req_valid), .dmem_req_ready(dmem_req_ready),
        .dmem_req_write(dmem_req_write), .dmem_req_addr(dmem_req_addr),
        .dmem_req_wdata(dmem_req_wdata), .dmem_req_wstrb(dmem_req_wstrb),
        .dmem_resp_valid(dmem_resp_valid), .dmem_resp_ready(dmem_resp_ready),
        .dmem_resp_rdata(dmem_resp_rdata), .dmem_resp_err(1'b0),
        .instr_access_fault(instr_access_fault),
        .instr_addr_fault(instr_addr_fault),
        .data_misaligned(data_misaligned),
        .data_access_fault(data_access_fault)
    );

    initial begin
        if (!$value$plusargs("HEX=%s", hex_file))
            $fatal(1, "Missing +HEX=<word-hex-file>");
        if (!$value$plusargs("MAX_CYCLES=%d", max_cycles))
            max_cycles = 100000;
        for (i = 0; i < MEM_WORDS; i = i + 1)
            memory[i] = 0;
        $readmemh(hex_file, memory);
        repeat (4) @(negedge clk);
        rst = 0;
    end

    always @(posedge clk) begin
        if (rst) begin
            dmem_pending <= 0;
            imem_rdata <= 0;
            dmem_resp_valid <= 0;
            exit_pending <= 0;
            cycles <= 0;
            commits <= 0;
            branches <= 0;
            branch_taken <= 0;
            branch_pred_taken <= 0;
            branch_mispredicts <= 0;
        end else begin
            cycles <= cycles + 1;
            if (cycles >= max_cycles) begin
                $display("RESULT TIMEOUT bp=%0d cycles=%0d commits=%0d branches=%0d mispredicts=%0d", BP_ENABLE, cycles, commits, branches, branch_mispredicts);
                $fatal(1, "Timeout");
            end

            if (instr_access_fault || instr_addr_fault || data_misaligned || data_access_fault) begin
                $display("RESULT FAULT bp=%0d cycles=%0d ia=%0d im=%0d dm=%0d da=%0d", BP_ENABLE, cycles, instr_access_fault, instr_addr_fault, data_misaligned, data_access_fault);
                $fatal(1, "Unexpected architectural fault diagnostic");
            end

            if (dut.WB_commit)
                commits <= commits + 1;
            if (dut.EX_valid && dut.MEM_ready && dut.EX_branch) begin
                branches <= branches + 1;
                if (dut.EX_branch_taken)
                    branch_taken <= branch_taken + 1;
                if (dut.EX_spec_taken)
                    branch_pred_taken <= branch_pred_taken + 1;
                if (dut.EX_branch_mispredict)
                    branch_mispredicts <= branch_mispredicts + 1;
            end

            if (imem_en) begin
                if (imem_addr < BASE || imem_addr >= LAST || imem_addr[1:0] != 0)
                    $fatal(1, "Bad instruction address %08x", imem_addr);
                imem_rdata <= memory[(imem_addr - BASE) >> 2];
            end

            if (dmem_resp_valid && dmem_resp_ready) begin
                dmem_resp_valid <= 0;
                dmem_pending <= 0;
                if (exit_pending) begin
                    if (exit_code == 1)
                        $display("RESULT PASS bp=%0d cycles=%0d commits=%0d branches=%0d taken=%0d pred_taken=%0d mispredicts=%0d", BP_ENABLE, cycles, commits, branches, branch_taken, branch_pred_taken, branch_mispredicts);
                    else
                        $display("RESULT FAIL code=%0d bp=%0d cycles=%0d commits=%0d branches=%0d taken=%0d pred_taken=%0d mispredicts=%0d", exit_code, BP_ENABLE, cycles, commits, branches, branch_taken, branch_pred_taken, branch_mispredicts);
                    $finish;
                end
            end
            if (dmem_req_valid && dmem_req_ready) begin
                if (dmem_req_addr < BASE || dmem_req_addr >= LAST || dmem_req_addr[1:0] != 0)
                    $fatal(1, "Bad data address %08x", dmem_req_addr);
                dmem_resp_rdata <= memory[(dmem_req_addr - BASE) >> 2];
                dmem_resp_valid <= 1;
                dmem_pending <= 1;
                if (dmem_req_write) begin
                    for (lane = 0; lane < 4; lane = lane + 1)
                        if (dmem_req_wstrb[lane])
                            memory[(dmem_req_addr - BASE) >> 2][8*lane +: 8] <= dmem_req_wdata[8*lane +: 8];
                    if (dmem_req_addr == tohost_addr && |dmem_req_wstrb) begin
                        exit_pending <= 1;
                        exit_code <= dmem_req_wdata;
                    end
                end
            end
        end
    end

    // The linker emits the tohost address to a plusarg. Keep this separate from
    // the memory model so any valid program layout can be used.
    initial begin
        if (!$value$plusargs("TOHOST=%h", tohost_addr))
            $fatal(1, "Missing +TOHOST=<hex-address>");
    end
endmodule

module tb_riscv_bp_on;
    tb_riscv_tests #(.BP_ENABLE(1)) testbench();
endmodule

module tb_riscv_bp_off;
    tb_riscv_tests #(.BP_ENABLE(0)) testbench();
endmodule

