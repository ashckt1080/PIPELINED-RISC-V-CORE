`timescale 1ns / 1ps

module load_store_unit(
    input clk,
    input rst,
    input mem_valid,
    input mem_read,
    input mem_write,
    input [2:0] mem_funct3,
    input [31:0] mem_addr,
    input [31:0] mem_store_data,
    output req_valid,
    input req_ready,
    output req_write,
    output [31:0] req_addr,
    output [31:0] req_wdata,
    output reg [3:0] req_wstrb,
    input resp_valid,
    output resp_ready,
    input [31:0] resp_rdata,
    input resp_err,
    output mem_ready,
    output reg [31:0] mem_load_result,
    output mem_misaligned,
    output mem_access_fault
    );

    reg pending;
    wire mem_op;
    wire valid_load;
    wire valid_store;
    wire invalid_op;
    wire half_access;
    wire word_access;
    wire [4:0] shift_bits;
    wire [31:0] shifted_read;
    wire response_fire;

    assign mem_op = mem_valid && (mem_read || mem_write);
    assign valid_load = (mem_funct3 == 3'b000) || (mem_funct3 == 3'b001) || (mem_funct3 == 3'b010) || (mem_funct3 == 3'b100) || (mem_funct3 == 3'b101);
    assign valid_store = (mem_funct3 == 3'b000) || (mem_funct3 == 3'b001) || (mem_funct3 == 3'b010);
    assign invalid_op = mem_op && ((mem_read && mem_write) || (mem_read && !valid_load) || (mem_write && !valid_store));
    assign half_access = (mem_funct3 == 3'b001) || (mem_read && mem_funct3 == 3'b101);
    assign word_access = (mem_funct3 == 3'b010);
    assign mem_misaligned = mem_op && !invalid_op && ((half_access && mem_addr[0]) || (word_access && |mem_addr[1:0]));

    assign shift_bits = {mem_addr[1:0], 3'b000};
    assign req_addr = {mem_addr[31:2], 2'b00};
    assign req_write = mem_write;
    assign req_wdata = mem_store_data << shift_bits;
    always @(*) begin
        req_wstrb = 4'b0000;
        if(mem_write) begin
            case (mem_funct3)
                3'b000: req_wstrb = 4'b0001 << mem_addr[1:0];
                3'b001: req_wstrb = 4'b0011 << mem_addr[1:0];
                3'b010: req_wstrb = 4'b1111;
                default: req_wstrb = 4'b0000;
            endcase
        end
    end

    assign shifted_read = resp_rdata >> shift_bits;
    always @(*) begin
        case (mem_funct3)
            3'b000: mem_load_result = {{24{shifted_read[7]}}, shifted_read[7:0]};
            3'b001: mem_load_result = {{16{shifted_read[15]}}, shifted_read[15:0]};
            3'b010: mem_load_result = resp_rdata;
            3'b100: mem_load_result = {24'b0, shifted_read[7:0]};
            3'b101: mem_load_result = {16'b0, shifted_read[15:0]};
            default: mem_load_result = 32'b0;
        endcase
    end

    assign req_valid = !rst && mem_op && !pending && !invalid_op && !mem_misaligned;
    assign resp_ready = !rst && pending;
    assign response_fire = resp_valid && resp_ready;
    assign mem_access_fault = invalid_op || (response_fire && resp_err);
    assign mem_ready = !mem_op || invalid_op || mem_misaligned || response_fire;

    always @(posedge clk) begin
        if(rst) begin
            pending <= 1'b0;
        end

        else if(req_valid && req_ready) begin
            pending <= 1'b1;
        end

        else if(response_fire) begin
            pending <= 1'b0;
        end
    end

endmodule
