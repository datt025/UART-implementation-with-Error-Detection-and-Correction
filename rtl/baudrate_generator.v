module baudrate_generator #(
  parameter DIV_WIDTH = 16
) (
  input clk, reset,
  input [DIV_WIDTH-1:0] baud_div,  // so chu ky clk giua 2 xung en_16x (ghi tu CSR); 0 duoc coi nhu 1
  output reg en_16x                // xung cho phep 1 chu ky clk, tan so = 16 * baud, tren mien clk
);
  // baud_div = round(clk_hz / (16 * baud)). Vi du clk 50 MHz, 115200 baud -> 27
  wire [DIV_WIDTH-1:0] limit = (baud_div == {DIV_WIDTH{1'b0}}) ? {DIV_WIDTH{1'b0}}
                                                              : baud_div - 1'b1;
  reg [DIV_WIDTH-1:0] counter;
  // counter >= limit (khong phai ==): doi baud_div luc counter dang chay van an toan
  always @(posedge clk or posedge reset) begin
    if (reset) begin
      counter <= {DIV_WIDTH{1'b0}};
      en_16x <= 1'b0;
    end
    else begin
      if (counter >= limit) begin
        counter <= {DIV_WIDTH{1'b0}};
        en_16x <= 1'b1;
      end
      else begin
        counter <= counter + 1'b1;
        en_16x <= 1'b0;
      end
    end
  end
endmodule
