`timescale 1ns / 1ps

module mem_wb_register(
    input clk,
    input rst,
    input mem_wb_enable,
    input valid_in,
    input [31:0] wb_data_in,
    input [4:0] rd_addr_in,
    input reg_write_in,
    output reg valid_out,
    output reg [31:0] wb_data_out,
    output reg [4:0] rd_addr_out,
    output reg reg_write_out
    );

    always @(posedge clk) begin
        if(rst) begin
            valid_out <= 1'b0;
            wb_data_out <= 32'b0;
            rd_addr_out <= 5'b0;
            reg_write_out <= 1'b0;
        end

        else if(mem_wb_enable) begin
            valid_out <= valid_in;
            wb_data_out <= wb_data_in;
            rd_addr_out <= rd_addr_in;
            reg_write_out <= reg_write_in;
        end
    end

endmodule
