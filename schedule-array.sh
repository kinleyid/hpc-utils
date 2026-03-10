#!/bin/bash

# Use this script to schedule a script to run with multiple inputs
# E.g.:
# bash schedule-array.sh myscript.sh arg1 arg2 -- v1 v2 v3 v4
# Where myscript.sh arg1 arg2 is a command that will be scheduled to
# run first with v1, then with v2, etc.

n_args=$(echo $@ | wc -w)
if [[ $n_args -eq 0 ]]; then
    echo "Schedule an array job as follows:"
    echo "  bash schedule-array.sh [--max <n>] script.sh arg1 arg2 -- e1 e2 e3"
    echo "This will cause the following commands to be scheduled in a slurm job array:"
    echo "  bash script.sh arg1 arg2 e1"
    echo "  bash script.sh arg1 arg2 e2"
    echo "  bash script.sh arg1 arg2 e3"
    echo "With a maximum of <n> (default 8) jobs running simultaneously (one on each CPU)"
    exit 1
fi

first_arg=$1
if [ "$first_arg" = "-sub" ]; then
    # 1th arg will be out_dir
    out_dir=$2
    shift 2
    echo $out_dir
    echo $@
else
    # Get location of this very file---we'll need to call it recursively, and we'll need to know where to store output
    this_script=$(realpath $0)
    script_dir=$(dirname $this_script)
    out_dir=${script_dir}/slurm-output
    mkdir -p $out_dir
    echo "Output will be in ${out_dir}"
    max_jobs=8
    if [ $1 = "--max" ]; then
        max_jobs=$2
        shift 2
    fi
    echo "Using max jobs = ${max_jobs}"
    if [ $max_jobs -eq 8 ]; then
        echo "To increase (or decrease this) use:"
        echo "  bash schedule-array.sh --max <n> ..."
    fi
fi

# Parse arguments
cmd=""
args=""
dd=0 # Double dash encountered yet?
for arg in $@; do
    if [ $dd -eq 0 ]; then
        if [ "$arg" = "--" ]; then
            dd=1
        else
            cmd="$cmd $arg"
        fi
    else
        args="$args $arg"
    fi
done

if [[ $dd -eq 0 ]]; then
    echo "No -- separator detected."
    echo "Did you remember to separate the array from the rest of the command with -- ?"
    exit 1
fi

if [ "$first_arg" = "-sub" ]; then
    # Run job

    # Get current value of array
    arr=($args)
    arr_val=${arr[$SLURM_ARRAY_TASK_ID]}
    # Create name for log file
    log_name="${out_dir}/$(echo $cmd | sed 's/[^a-zA-Z0-9._-]/_/g')_${arr_val}_${SLURM_ARRAY_JOB_ID}_${SLURM_ARRAY_TASK_ID}.log"
    # Put a timestamp in the log file
    # This is important because slurm can restart jobs. If this happens,
    # we want to be able to look at the log and see the output from all
    # runs, not just the most recent run that overwrote any previous ones.
    echo ":::: NOTE FROM schedule-array.sh: Starting job at $(date) on ${SLURMD_NODENAME}" >> $log_name
    # Run command
    bash $cmd $arr_val >> $log_name 2>&1
else
    # Build index, then run job
    arr_len=$(echo $args | wc -w)
    max_idx=$((arr_len - 1))
    # Set name for job
    cmd_len=$(echo $cmd | wc -w)
    last_cmd_idx=$(($cmd_len - 1))
    cmd_arr=($cmd)
    last_cmd=${cmd_arr[$last_cmd_idx]}
    job_name=$(basename $last_cmd)
    echo "Job name is $job_name"
    sbatch --array=0-$max_idx%${max_jobs} \
        --cpus-per-task=1 --mem=12G --output=/dev/null --job-name=$job_name \
        $this_script -sub $out_dir $cmd -- $args
fi

