#include <stdio.h>
#include "xil_io.h"
#include <stdlib.h>
#include <stdbool.h>


const int FRAME_POS_INJECTION_REGISTER = 0x43C00000 ;
const int WORD_POS_INJECTION_REGISTER = 0x43C00004 ;
const int FAULT_WORD_MASK_INJECTION_REGISTER = 0x43C00008 ;
const int COMMAND_INJECTION_REGISTER = 0x43C0000C ;//bit 0 ICAP READY (1 for ICAPE injector)
												   //bit 1 ICAP abiter Request icap
												   //bit 2 ICAP injector Start (When it starts it is been turned to 0)
												   //bit 3 ICAP injector desync from ICAP
												   //bit 4 ICAP injector get next from fifo (Auto turned to 0)
												   //bit 5 ICAP injector reset fifo
const int STATUS_REGISTER = 0x43C00010;//bit 0 ICAPE synced
                                       //bit 1 Fault injector busy
                                       //bit 2 fifo full
                                       //bit 3 fifo empty
const int FRAME_ECC_STATUS_FIFO = 0x43C00014;
const int FRAME_ECC_FAR_FIFO = 0x43C00018;
const int FRAME_ECC_SYNDROME_FIFO = 0x43C0001C;


int num_of_injections=4;
int Frames[] = {0x908,0x906,0x904,0x902,0x901};
int Word_pos[] = {1,2,3,0,0};
int Fault_word_masks[] = {0x1,0x2,0x200,0x4,0};
int far_errors[] ={0,0,0,0,0,0};

int ECC_status,ECC_error_single,ECC_error,CRC_error=0;
int ECC_far =0;
int ECC_Syndrome_Bit=0;
int ECC_Syndrome_Word=0;
int ECC_SYNDROME=0;
void icap_on(){
    Xil_Out32(0xF8007000,0x4600E07F);
    Xil_Out32(COMMAND_INJECTION_REGISTER,1);

}

int bitExtracted(int number, int p , int k)
{
    return (((1 << k) - 1) & (number >> (p)));
}

int FI_axi_busy(void){
	return (Xil_In32(STATUS_REGISTER)&2)/2;//Fault injection busy status is in status register bit 1
}
int FI_axi_ready(void){
	return !FI_axi_busy();
}
int FI_axi_synced(void){
	return Xil_In32(STATUS_REGISTER)&1;//Fault Injection synced (to icape) status is in status register bit 0
}
int FI_axi_fifo_empty(void){
	return bitExtracted(Xil_In32(STATUS_REGISTER),3,1);
}
void FI_Desync(void){
	while(FI_axi_synced()) Xil_Out32(COMMAND_INJECTION_REGISTER, 8+2+1);
}
void FI_start(void){
	Xil_Out32(COMMAND_INJECTION_REGISTER, 4+2+1);
}
void FI_Desconnect(void){
	while(FI_axi_busy());
	if(FI_axi_synced()){
		FI_Desync();
	}
	while(FI_axi_synced());
	Xil_Out32(COMMAND_INJECTION_REGISTER, 1);
}

void FI_Wait_synced(){
	while(!FI_axi_synced());
}

void FI_Wait_until_ready(){
	while(FI_axi_busy());
}

void FI_inject(int Frame,int Word_pos,int Fault_mask){
	Xil_Out32(FRAME_POS_INJECTION_REGISTER, Frame);
	Xil_Out32(WORD_POS_INJECTION_REGISTER, Word_pos);
	Xil_Out32(FAULT_WORD_MASK_INJECTION_REGISTER, Fault_mask);
	FI_start();
}
void FI_inject_multiple(int words,int Frames[],int Word_pos[],int Fault_word_masks[]){
	for (int i =0;i<words;i++){
		FI_Wait_until_ready();
		FI_inject(Frames[i],Word_pos[i],Fault_word_masks[i]);
	}
}

int find_elem( int value, const int a[], int n )
{
    int i = 0;

    while ( i < n && a[i] != value ) i++;

    return i == n ? -1 : i;
}
int extract_word(int syndrome){// https://forums.xilinx.com/t5/Other-FPGA-Architecture/How-can-we-infer-a-word-in-a-frame-from-syndrome-value-FRAME/td-p/558953
	if(syndrome<0xA0){
		return syndrome-0x99;
	}else if(syndrome<0xC0){
		return syndrome-0x9a;
	}else if(syndrome<=0xFF){
		return syndrome-0x9b;
	}else{
		return syndrome;
	}
}
void injection (void){

	FI_inject_multiple(num_of_injections,Frames,Word_pos,Fault_word_masks);
	FI_Wait_until_ready();
	xil_printf("Injection Done \n\r");
    FI_Desync();

}
void check_results(void)//TODO redo on vhdl
{
	int count=0;

	while(count<=num_of_injections){
		if(! FI_axi_fifo_empty()){

			Xil_Out32(COMMAND_INJECTION_REGISTER, 0x8);
			ECC_status = Xil_In32(FRAME_ECC_STATUS_FIFO);
			CRC_error=bitExtracted(ECC_status,0,1);
			ECC_error=bitExtracted(ECC_status,1,1);
			ECC_error_single=bitExtracted(ECC_status,2,1);
			if(ECC_error){
				ECC_far = Xil_In32(FRAME_ECC_FAR_FIFO);

				if (find_elem(ECC_far,far_errors,6)==-1){
					ECC_SYNDROME = Xil_In32(FRAME_ECC_SYNDROME_FIFO);

					far_errors[count]=ECC_far;
					ECC_Syndrome_Bit = bitExtracted(ECC_SYNDROME,0,5);
					ECC_Syndrome_Word = extract_word(bitExtracted(ECC_SYNDROME,5,8));

					xil_printf("CRC:%x,ECC:%x,ECC_SINGLE:%x\nFar:%x\nWord:%x,Bit:%x,Syndrome:%x\n\r",CRC_error,ECC_error,ECC_error_single,ECC_far,ECC_Syndrome_Word,ECC_Syndrome_Bit,ECC_SYNDROME);
				count++;
				}
			}
		}

	}
}
int main(void)
{
    init_platform();

	icap_on();
	injection();
	FI_Desconnect();


	xil_printf("Done\n\r");

    cleanup_platform();
	return 0;
}
