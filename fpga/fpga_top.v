`timescale 1ns / 1ps

module fpga_top(
    input clk,
    input rst,
    output [3:0] led
    );

    wire imem_en;
    wire [31:0] imem_addr;
    reg [31:0] imem_rdata;

    wire dmem_req_valid;
    wire dmem_req_ready;
    wire dmem_req_write;
    wire [31:0] dmem_req_addr;
    wire [31:0] dmem_req_wdata;
    wire [3:0] dmem_req_wstrb;
    reg dmem_resp_valid;
    wire dmem_resp_ready;
    reg [31:0] dmem_resp_rdata;

    wire instr_access_fault;
    wire instr_addr_fault;
    wire data_misaligned;
    wire data_access_fault;
    wire [3:0] cpu_debug_led;

    (* rom_style = "block" *) reg [31:0] instruction_memory [0:255];
    (* ram_style = "block" *) reg [31:0] data_memory [0:255];

    integer i;

    initial begin
        for(i = 0; i < 256; i = i + 1) begin
            instruction_memory[i] = 32'h00000013;
        end

        instruction_memory[0] = 32'h00500093;
        instruction_memory[1] = 32'h00700113;
        instruction_memory[2] = 32'h002081b3;
        instruction_memory[3] = 32'h00302023;
        instruction_memory[4] = 32'h00002203;
        instruction_memory[5] = 32'h00320463;
        instruction_memory[6] = 32'h00100293;
        instruction_memory[7] = 32'h00900293;
        instruction_memory[8] = 32'h00502223;
        instruction_memory[9] = 32'h0000006f;
    end

    assign dmem_req_ready = !dmem_resp_valid;

    always @(posedge clk) begin
        if(imem_en) begin
            imem_rdata <= instruction_memory[imem_addr[9:2]];
        end
    end

    always @(posedge clk) begin
        if(rst) begin
            dmem_resp_valid <= 1'b0;
        end

        else begin
            if(dmem_resp_valid && dmem_resp_ready) begin
                dmem_resp_valid <= 1'b0;
            end

            if(dmem_req_valid && dmem_req_ready) begin
                dmem_resp_rdata <= data_memory[dmem_req_addr[9:2]];
                dmem_resp_valid <= 1'b1;

                if(dmem_req_write) begin
                    if(dmem_req_wstrb[0]) begin
                        data_memory[dmem_req_addr[9:2]][7:0] <= dmem_req_wdata[7:0];
                    end

                    if(dmem_req_wstrb[1]) begin
                        data_memory[dmem_req_addr[9:2]][15:8] <= dmem_req_wdata[15:8];
                    end

                    if(dmem_req_wstrb[2]) begin
                        data_memory[dmem_req_addr[9:2]][23:16] <= dmem_req_wdata[23:16];
                    end

                    if(dmem_req_wstrb[3]) begin
                        data_memory[dmem_req_addr[9:2]][31:24] <= dmem_req_wdata[31:24];
                    end
                end
            end
        end
    end

    (* keep_hierarchy = "yes", dont_touch = "yes" *) cpu_top #(
        .RESET_PC(32'h00000000),
        .BP_ENABLE(1'b1)
    ) cpu_inst(
        .clk(clk),
        .rst(rst),
        .imem_en(imem_en),
        .imem_addr(imem_addr),
        .imem_rdata(imem_rdata),
        .dmem_req_valid(dmem_req_valid),
        .dmem_req_ready(dmem_req_ready),
        .dmem_req_write(dmem_req_write),
        .dmem_req_addr(dmem_req_addr),
        .dmem_req_wdata(dmem_req_wdata),
        .dmem_req_wstrb(dmem_req_wstrb),
        .dmem_resp_valid(dmem_resp_valid),
        .dmem_resp_ready(dmem_resp_ready),
        .dmem_resp_rdata(dmem_resp_rdata),
        .dmem_resp_err(1'b0),
        .instr_access_fault(instr_access_fault),
        .instr_addr_fault(instr_addr_fault),
        .data_misaligned(data_misaligned),
        .data_access_fault(data_access_fault),
        .debug_led(cpu_debug_led)
    );

    assign led[0] = cpu_debug_led[0] ^ instr_access_fault;
    assign led[1] = cpu_debug_led[1] ^ instr_addr_fault;
    assign led[2] = cpu_debug_led[2] ^ data_misaligned;
    assign led[3] = cpu_debug_led[3] ^ data_access_fault;

endmodule
