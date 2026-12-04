module baudrate_generator #(
  parameter sys_clk = 50000000
) ( 
  input clk, reset,
  input [2:0] baud_rate_sel,
  output reg en_16x              // xung cho phep 1 chu ky clk, tan so = 16 * baud, tren mien clk
);
  localparam max_limit = ((sys_clk + 8 * 1200) / (16 * 1200)) - 1;
  localparam width = $clog2(max_limit + 1);
  reg [width-1:0] limit;         // so chu ky clk giua 2 xung en_16x = limit + 1
  always @(*) begin
    case (baud_rate_sel)
        3'b000: limit = ((sys_clk + 8 * 115200) / (16 * 115200)) - 1;  // 115200
        3'b001: limit = ((sys_clk + 8 * 57600)  / (16 * 57600)) - 1;   // 57600
        3'b010: limit = ((sys_clk + 8 * 38400)  / (16 * 38400)) - 1;   // 38400
        3'b011: limit = ((sys_clk + 8 * 19200)  / (16 * 19200)) - 1;   // 19200
        3'b100: limit = ((sys_clk + 8 * 9600)   / (16 * 9600)) - 1;    // 9600
        3'b101: limit = ((sys_clk + 8 * 4800)   / (16 * 4800)) - 1;    // 4800
        3'b110: limit = ((sys_clk + 8 * 2400)   / (16 * 2400)) - 1;    // 2400
        3'b111: limit = ((sys_clk + 8 * 1200)   / (16 * 1200)) - 1;    // 1200
        default: limit = ((sys_clk + 8 * 115200) / (16 * 115200)) - 1;
    endcase
  end
  reg [width-1:0] counter;
  always @(posedge clk or posedge reset) begin
    if (reset) begin
      counter <= {width{1'b0}};
      en_16x <= 1'b0;
    end
    else begin
      if (counter >= limit) begin
        counter <= {width{1'b0}};
        en_16x <= 1'b1;
      end
      else begin
        counter <= counter + 1'b1;
        en_16x <= 1'b0;
      end
    end
  end
endmodule
