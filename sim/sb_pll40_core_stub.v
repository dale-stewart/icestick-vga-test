// Simulation stand-in for the iCE40 SB_PLL40_CORE primitive.
//
// Passes the reference clock straight through and reports lock immediately.
// The real PLL turns 12 MHz into 25.125 MHz; the testbench simply drives the
// reference input at the pixel clock instead, since only the clock edges
// matter to the logic being tested.

`timescale 1ns / 1ps

module SB_PLL40_CORE
   #(
    parameter FEEDBACK_PATH = "SIMPLE",
    parameter PLLOUT_SELECT = "GENCLK",
    parameter DIVR = 4'b0000,
    parameter DIVF = 7'b0000000,
    parameter DIVQ = 3'b000,
    parameter FILTER_RANGE = 3'b000
    )
    (
    input  REFERENCECLK,
    output PLLOUTCORE,
    output LOCK,
    input  RESETB,
    input  BYPASS
    );

    assign PLLOUTCORE = REFERENCECLK;
    assign LOCK = 1'b1;

endmodule
